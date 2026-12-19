#include "fleetcontrollte.h"

#include <algorithm>

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QNetworkCookie>
#include <QNetworkCookieJar>
#include <QSettings>
#include <QStandardPaths>
#include <QUrl>
#ifdef Q_OS_WIN
#include <windows.h>
#include <dpapi.h>
#endif

namespace {
QString sessionPath() {
  return QDir(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation))
      .filePath(QStringLiteral("fleetcontrol-session"));
}

const auto sessionCookie = QByteArrayLiteral("fc_session");
const auto provisioningDisabled = QStringLiteral("FleetControl/provisionedLoginDisabled");

QString loginPath() { return sessionPath() + QStringLiteral("-login"); }

QByteArray protectLogin(const QByteArray& bytes, bool encrypt) {
#ifdef Q_OS_WIN
  if (bytes.isEmpty()) return {};
  DATA_BLOB input{static_cast<DWORD>(bytes.size()),
                  reinterpret_cast<BYTE*>(const_cast<char*>(bytes.constData()))};
  DATA_BLOB output{};
  const BOOL ok = encrypt
      ? CryptProtectData(&input, L"QOpenHD FleetControl", nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)
      : CryptUnprotectData(&input, nullptr, nullptr, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output);
  if (!ok) return {};
  const QByteArray result(reinterpret_cast<const char*>(output.pbData), static_cast<int>(output.cbData));
  LocalFree(output.pbData);
  return result;
#else
  Q_UNUSED(encrypt)
  return bytes;
#endif
}

bool saveAccountData(const QString& path, const QByteArray& data) {
  const auto bytes = protectLogin(data, true);
  QSaveFile file(path);
  return !bytes.isEmpty() && QDir().mkpath(QFileInfo(path).absolutePath())
      && file.open(QIODevice::WriteOnly)
      && file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner)
      && file.write(bytes) == bytes.size() && file.commit();
}

QVariantMap licenseMap(const QJsonObject& object) {
  const auto features = object.value(QStringLiteral("features")).toObject();
  QVariantMap result;
  const QString id = object.value(QStringLiteral("id")).toString();
  const QString plan = object.value(QStringLiteral("plan")).toString();
  const QString status = object.value(QStringLiteral("status")).toString();
  result.insert(QStringLiteral("id"), id);
  result.insert(QStringLiteral("plan"), plan);
  result.insert(QStringLiteral("status"), status);
  result.insert(QStringLiteral("expiresAt"), object.value(QStringLiteral("expiresAt")).toString());
  result.insert(QStringLiteral("daysRemaining"), object.value(QStringLiteral("daysRemaining")).toInt());
  result.insert(QStringLiteral("craftId"), object.value(QStringLiteral("craftId")).toString());
  result.insert(QStringLiteral("mavlinkAllowed"), features.value(QStringLiteral("mavlinkTelemetry")).toBool());
  result.insert(QStringLiteral("video1Allowed"), features.value(QStringLiteral("videoStreaming")).toBool());
  result.insert(QStringLiteral("video2Allowed"), features.value(QStringLiteral("videoStreaming")).toBool() &&
                    features.value(QStringLiteral("multiCamera")).toBool() &&
                    features.value(QStringLiteral("videoStreams")).toInt() >= 2);
  result.insert(QStringLiteral("label"), QStringLiteral("%1  ·  %2  ·  %3").arg(plan, status, id.left(18)));
  return result;
}

QVariantMap craftMap(const QJsonObject& object) {
  QVariantMap result;
  const QString id = object.value(QStringLiteral("id")).toString();
  const QString name = object.value(QStringLiteral("name")).toString();
  result.insert(QStringLiteral("id"), id);
  result.insert(QStringLiteral("name"), name);
  result.insert(QStringLiteral("callsign"), object.value(QStringLiteral("callsign")).toString());
  result.insert(QStringLiteral("licenseId"), object.value(QStringLiteral("licenseId")).toString());
  result.insert(QStringLiteral("mavlink"), object.value(QStringLiteral("mavlinkEnabled")).toBool(true));
  bool video1 = false;
  bool video2 = false;
  const auto streams = object.value(QStringLiteral("video")).toObject()
                           .value(QStringLiteral("streams")).toArray();
  for (const auto& value : streams) {
    const auto stream = value.toObject();
    if (stream.value(QStringLiteral("index")).toInt() == 0)
      video1 = stream.value(QStringLiteral("enabled")).toBool();
    if (stream.value(QStringLiteral("index")).toInt() == 1)
      video2 = stream.value(QStringLiteral("enabled")).toBool();
  }
  result.insert(QStringLiteral("video1"), video1);
  result.insert(QStringLiteral("video2"), video2);
  result.insert(QStringLiteral("label"), QStringLiteral("%1  ·  %2").arg(name, id.left(24)));
  return result;
}
}  // namespace

FleetControlLte::FleetControlLte(QObject* parent)
    : QObject(parent), m_network(this) {
  connect(&m_timer, &QTimer::timeout, this, &FleetControlLte::refreshLocalStatus);
  m_timer.start(5000);
  refreshLocalStatus();
  m_session_retry.setSingleShot(true);
  m_session_retry.setInterval(30000);
  connect(&m_session_retry, &QTimer::timeout, this, &FleetControlLte::restoreSession);
  m_npu_license_refresh.setInterval(60000);
  connect(&m_npu_license_refresh, &QTimer::timeout, this,
          &FleetControlLte::refreshNpuLicense);
  QTimer::singleShot(0, this, &FleetControlLte::restoreSession);
}

void FleetControlLte::saveSession() {
  const auto cookies = m_network.cookieJar()->cookiesForUrl(QUrl(m_endpoint + "/api/session"));
  for (const auto& cookie : cookies) {
    if (cookie.name() != sessionCookie || !cookie.isSecure() || cookie.isSessionCookie()) continue;
    saveAccountData(sessionPath(), cookie.toRawForm());
    return;
  }
}

void FleetControlLte::forgetSession() {
  m_session_retry.stop();
  QFile::remove(sessionPath());
  const auto cookies = m_network.cookieJar()->cookiesForUrl(QUrl(m_endpoint + "/api/session"));
  for (const auto& cookie : cookies)
    if (cookie.name() == sessionCookie) m_network.cookieJar()->deleteCookie(cookie);
}

void FleetControlLte::setAccount(const QJsonObject& account) {
  m_account_name = account.value(QStringLiteral("displayName")).toString(
      account.value(QStringLiteral("username")).toString());
  m_authenticated = true;
  setNpuLicensed(account.value(QStringLiteral("npuLicensed")).toBool());
  m_npu_license_refresh.start();
  emit statusChanged();
}

void FleetControlLte::setNpuLicensed(bool licensed) {
  if (m_npu_licensed == licensed) return;
  m_npu_licensed = licensed;
  emit npuLicensedChanged();
}

void FleetControlLte::refreshNpuLicense() {
  if (!m_authenticated || m_busy) return;
  const auto cookies = m_network.cookieJar()->cookiesForUrl(
      QUrl(m_endpoint + QStringLiteral("/api/session")));
  if (std::none_of(cookies.cbegin(), cookies.cend(), [](const auto& cookie) {
        return cookie.name() == sessionCookie;
      })) {
    setNpuLicensed(false);
  }
  request("GET", QStringLiteral("/api/session"), {},
          [this](const QJsonObject& object, int status, const QString& error) {
    if (!m_authenticated || status != 200 || !error.isEmpty()) return;
    setNpuLicensed(object.value(QStringLiteral("authenticated")).toBool() &&
                   object.value(QStringLiteral("account")).toObject()
                       .value(QStringLiteral("npuLicensed")).toBool());
  });
}

void FleetControlLte::restoreSession() {
  if (m_authenticated || m_busy) return;
  QFile file(sessionPath());
  if (!file.open(QIODevice::ReadOnly)) {
    restoreProvisionedLogin();
    return;
  }
  const auto cookies = QNetworkCookie::parseCookies(protectLogin(file.read(16384), false));
  file.close();
  const QUrl endpoint(m_endpoint + "/api/session");
  if (cookies.size() != 1 || cookies.front().name() != sessionCookie
      || !cookies.front().isSecure() || cookies.front().isSessionCookie()
      || cookies.front().expirationDate() <= QDateTime::currentDateTimeUtc()
      || !m_network.cookieJar()->setCookiesFromUrl(cookies, endpoint)) {
    forgetSession();
    restoreProvisionedLogin();
    return;
  }
  setBusy(true);
  setStatusText(QStringLiteral("Restoring FleetControl session…"));
  request("GET", QStringLiteral("/api/session"), {},
          [this](const QJsonObject& object, int status, const QString&) {
    setBusy(false);
    if (status == 200 && object.value(QStringLiteral("authenticated")).toBool()) {
      setAccount(object.value(QStringLiteral("account")).toObject());
      refreshAccount();
    } else if (status == 401) {
      setStatusText(QStringLiteral("FleetControl session expired. Sign in again."));
      restoreProvisionedLogin();
    } else {
      setStatusText(QStringLiteral("Could not reach FleetControl. Retrying the saved session…"));
      m_session_retry.start();
    }
  });
}

void FleetControlLte::restoreProvisionedLogin() {
  QFile saved(loginPath());
  if (saved.open(QIODevice::ReadOnly)) {
    const auto object = QJsonDocument::fromJson(protectLogin(saved.read(16384), false)).object();
    const auto username = object.value("username").toString();
    const auto password = object.value("password").toString();
    if (!username.isEmpty() && !password.isEmpty()) {
      signIn(username, password, true);
      return;
    }
  }
  if (QSettings().value(provisioningDisabled, false).toBool()) return;
  QFile file(QStringLiteral("/root/.config/OpenHD/FleetControlCredentials.json"));
  if (!file.open(QIODevice::ReadOnly)) return;
  QJsonParseError parse_error{};
  const auto document = QJsonDocument::fromJson(file.readAll(), &parse_error);
  if (parse_error.error != QJsonParseError::NoError || !document.isObject()) return;
  const auto object = document.object();
  const QString username = object.value(QStringLiteral("username")).toString();
  const QString password = object.value(QStringLiteral("password")).toString();
  if (!username.trimmed().isEmpty() && !password.isEmpty()) signIn(username.trimmed(), password, true);
}

void FleetControlLte::setBusy(bool value) {
  if (m_busy == value) return;
  m_busy = value;
  emit statusChanged();
}

void FleetControlLte::setStatusText(const QString& value) {
  if (m_status_text == value) return;
  m_status_text = value;
  emit statusChanged();
}

QString FleetControlLte::responseError(const QJsonObject& object,
                                       const QString& fallback) {
  const QString message = object.value(QStringLiteral("message")).toString();
  return message.isEmpty() ? fallback : message;
}

void FleetControlLte::request(const QByteArray& method, const QString& path,
                              const QJsonObject& body, ReplyHandler handler, bool anonymous) {
  QNetworkRequest networkRequest(QUrl(m_endpoint + path));
  networkRequest.setTransferTimeout(30000);
  networkRequest.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
  networkRequest.setHeader(QNetworkRequest::ContentTypeHeader,
                           QStringLiteral("application/json"));
  networkRequest.setRawHeader("Accept", "application/json");
  if (anonymous) {
    networkRequest.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    networkRequest.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
  }
  QNetworkReply* reply = nullptr;
  const QByteArray payload = body.isEmpty() ? QByteArray() : QJsonDocument(body).toJson(QJsonDocument::Compact);
  if (method == "GET") reply = m_network.get(networkRequest);
  else if (method == "POST") reply = m_network.post(networkRequest, payload);
  else reply = m_network.sendCustomRequest(networkRequest, method, payload);
  const auto generation = m_session_generation;
  connect(reply, &QNetworkReply::finished, this,
          [this, reply, generation, handler = std::move(handler), anonymous]() {
    if (!anonymous && generation != m_session_generation) {
      reply->deleteLater();
      return;
    }
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    m_online=status>0;
    if (!anonymous && status == 401) {
      forgetSession();
      if (m_authenticated) {
        clearSession();
        if (QFile::exists(loginPath())) m_session_retry.start();
      }
    }
    emit statusChanged();
    QJsonParseError parseError{};
    const QJsonDocument document = QJsonDocument::fromJson(reply->readAll(), &parseError);
    const QJsonObject object = document.isObject() ? document.object() : QJsonObject{};
    QString error;
    if (reply->error() != QNetworkReply::NoError)
      error = FleetControlLte::responseError(object, reply->errorString());
    else if (parseError.error != QJsonParseError::NoError && status != 204)
      error = QStringLiteral("FleetControl returned an invalid response");
    handler(object, status, error);
    reply->deleteLater();
  });
}

void FleetControlLte::uploadSupportLogs(const QJsonObject& document) {
  request("POST", QStringLiteral("/api/support-logs"), document,
          [this](const QJsonObject& response, int status, const QString& error) {
    if (status == 201 && error.isEmpty()) {
      emit supportLogsUploaded(response, {});
    } else if (status == 0) {
      emit supportLogsUploaded({}, tr("Could not reach OpenHD.tech. Switch to a network with internet access and retry this bundle."));
    } else {
      emit supportLogsUploaded({}, responseError(response,
          tr("Could not upload the logs to OpenHD.tech. Try again.")));
    }
  }, true);
}

void FleetControlLte::login(const QString& username, const QString& password) {
  if (m_busy) return;
  if (username.trimmed().isEmpty() || password.isEmpty()) {
    setStatusText(QStringLiteral("Enter your operator ID or email and password"));
    return;
  }
  signIn(username.trimmed(), password, false);
}

void FleetControlLte::signIn(const QString& username, const QString& password, bool automatic) {
  ++m_session_generation;
  setNpuLicensed(false);
  m_session_retry.stop();
  setBusy(true);
  setStatusText(QStringLiteral("Signing in…"));
  request("POST", QStringLiteral("/api/login"),
          {{QStringLiteral("username"), username.trimmed()},
           {QStringLiteral("password"), password},
           {QStringLiteral("rememberMe"), true}},
          [this, username, password, automatic](const QJsonObject& object, int status, const QString& error) {
    if (!error.isEmpty() || !object.value(QStringLiteral("ok")).toBool()) {
      if (automatic && status == 401) QFile::remove(loginPath());
      if (automatic && (status == 0 || status >= 500)) m_session_retry.start();
      setBusy(false);
      setStatusText(error.isEmpty() ? QStringLiteral("Sign-in failed") : error);
      return;
    }
    setAccount(object.value(QStringLiteral("account")).toObject());
    saveSession();
    if (!saveAccountData(loginPath(), QJsonDocument(QJsonObject{
        {"username", username}, {"password", password}
    }).toJson(QJsonDocument::Compact))) qWarning("Could not save FleetControl login locally");
    setBusy(false);
    refreshAccount();
  });
}

void FleetControlLte::clearSession() {
  m_npu_license_refresh.stop();
  m_authenticated = false;
  setNpuLicensed(false);
  m_account_name.clear();
  m_licenses.clear();
  m_crafts.clear();
  m_settings_backups.clear();
  m_verified_license_id.clear();
  m_license_valid = false;
  m_license_verification.clear();
  m_certificate_installed = false;
  m_certificate_license_id.clear();
  m_certificate_status = QStringLiteral("No video certificate installed");
  m_certificate_expires_at.clear();
  emit statusChanged();
}

void FleetControlLte::logout() {
  if (m_busy) return;
  QSettings settings;
  settings.setValue(provisioningDisabled, true);
  settings.sync();
  QFile::remove(loginPath());
  ++m_session_generation;
  setBusy(true);
  request("POST", QStringLiteral("/api/logout"), {},
          [this](const QJsonObject&, int, const QString&) {
    forgetSession();
    setBusy(false);
    setStatusText(QStringLiteral("Signed out"));
  });
  // Local sign-out takes effect immediately even if the server is unreachable.
  forgetSession();
  clearSession();
}

void FleetControlLte::refreshAccount() {
  if (!m_authenticated || m_busy) return;
  setBusy(true);
  setStatusText(QStringLiteral("Loading licenses and craft…"));
  request("GET", QStringLiteral("/api/licenses"), {},
          [this](const QJsonObject& object, int status, const QString& error) {
    if (!error.isEmpty()) {
      if (status == 401) clearSession();
      setBusy(false); setStatusText(error); return;
    }
    QVariantList licenses;
    for (const auto& value : object.value(QStringLiteral("licenses")).toArray())
      licenses.append(licenseMap(value.toObject()));
    m_licenses = licenses;
    emit statusChanged();
    request("GET", QStringLiteral("/api/fleet"), {},
            [this](const QJsonObject& fleet, int status, const QString& fleetError) {
      if (!fleetError.isEmpty()) {
        if (status == 401) clearSession();
        setBusy(false); setStatusText(fleetError); return;
      }
      QVariantList crafts;
      for (const auto& value : fleet.value(QStringLiteral("systems")).toArray())
        crafts.append(craftMap(value.toObject()));
      m_crafts = crafts;
      setBusy(false);
      setStatusText(QStringLiteral("FleetControl account ready"));
      emit statusChanged();
    });
  });
}

void FleetControlLte::createCraft(const QString& name) {
  if (!m_authenticated || m_busy || name.trimmed().size() < 2) {
    if (name.trimmed().size() < 2) setStatusText(QStringLiteral("Enter a craft name"));
    return;
  }
  setBusy(true); setStatusText(QStringLiteral("Creating craft identity…"));
  request("POST", QStringLiteral("/api/vehicles"),
          {{QStringLiteral("name"), name.trimmed()}},
          [this](const QJsonObject& object, int, const QString& error) {
    setBusy(false);
    if (!error.isEmpty() || !object.value(QStringLiteral("ok")).toBool()) {
      setStatusText(error.isEmpty() ? QStringLiteral("Could not create craft") : error); return;
    }
    setStatusText(QStringLiteral("Craft ID created"));
    refreshAccount();
  });
}

void FleetControlLte::bindLicense(const QString& licenseId,
                                  const QString& craftId) {
  if (!m_authenticated || m_busy || licenseId.isEmpty() || craftId.isEmpty()) return;
  setBusy(true); setStatusText(QStringLiteral("Binding license to craft…"));
  request("POST", QStringLiteral("/api/licenses/%1/bind").arg(QString::fromUtf8(QUrl::toPercentEncoding(licenseId))),
          {{QStringLiteral("craftId"), craftId}},
          [this](const QJsonObject& object, int, const QString& error) {
    setBusy(false);
    if (!error.isEmpty() || !object.value(QStringLiteral("ok")).toBool()) {
      setStatusText(error.isEmpty() ? QStringLiteral("License binding failed") : error); return;
    }
    setStatusText(QStringLiteral("License permanently bound"));
    refreshAccount();
  });
}

void FleetControlLte::verifyLicense(const QString& licenseId) {
  if (!m_authenticated || m_busy || licenseId.isEmpty()) return;
  setBusy(true); setStatusText(QStringLiteral("Verifying license signature…"));
  request("POST", QStringLiteral("/api/licenses/%1/check").arg(QString::fromUtf8(QUrl::toPercentEncoding(licenseId))), {},
          [this, licenseId](const QJsonObject& object, int, const QString& error) {
    m_verified_license_id = licenseId;
    const auto result = object.value(QStringLiteral("result")).toObject();
    m_license_valid = error.isEmpty() && object.value(QStringLiteral("ok")).toBool() &&
                      result.value(QStringLiteral("valid")).toBool();
    m_license_verification = m_license_valid
        ? QStringLiteral("Valid · signature verified · expires %1").arg(result.value(QStringLiteral("expiresAt")).toString())
        : (error.isEmpty() ? QStringLiteral("License is not valid") : error);
    setBusy(false); setStatusText(m_license_verification); emit statusChanged();
    if (m_license_valid) requestVideoCertificate(licenseId);
  });
}

bool FleetControlLte::installCertificate(const QByteArray& certificate,
                                         QString& installedPath,
                                         QString& error) {
#ifdef Q_OS_LINUX
  const QString path =
      QStringLiteral("/config/openhd/premium_certificate.ohdcert");
  {
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
      error = file.errorString();
      return false;
    }
    if (file.write(certificate) != certificate.size() || !file.commit()) {
      error = file.errorString();
      return false;
    }
    installedPath = path;
    return true;
  }
#else
  Q_UNUSED(certificate)
  Q_UNUSED(installedPath)
  error = QStringLiteral(
      "QOpenHD is not running on the OpenHD Ground unit");
#endif
  return false;
}

void FleetControlLte::requestVideoCertificate(const QString& licenseId) {
  if (!m_authenticated || m_busy || licenseId.isEmpty()) return;
  setBusy(true);
  setStatusText(QStringLiteral("Issuing 30-day craft certificate..."));
  request("POST", QStringLiteral("/api/licenses/%1/video-certificate")
                      .arg(QString::fromUtf8(QUrl::toPercentEncoding(licenseId))),
          {}, [this, licenseId](const QJsonObject& object, int, const QString& error) {
    if (!error.isEmpty() || !object.value(QStringLiteral("ok")).toBool()) {
      m_certificate_installed = false;
      m_certificate_status = error.isEmpty()
          ? QStringLiteral("Certificate could not be issued") : error;
      setBusy(false); setStatusText(m_certificate_status); emit statusChanged();
      return;
    }
    const QByteArray certificate =
        object.value(QStringLiteral("certificate")).toString().toUtf8();
    QString path;
    QString installError;
    m_certificate_installed = installCertificate(certificate, path, installError);
    m_certificate_license_id = m_certificate_installed ? licenseId : QString{};
    if (m_certificate_installed) {
      const qint64 serverTime = QDateTime::fromString(
          object.value(QStringLiteral("serverTime")).toString(),
          Qt::ISODate).toSecsSinceEpoch();
      if (serverTime >= 1704067200LL && serverTime <= 2114380800LL) {
        const QString anchorPath =
            QStringLiteral("/config/openhd/trusted_time_anchor");
        QFile existingAnchor(anchorPath);
        qint64 existingTime = 0;
        if (existingAnchor.open(QIODevice::ReadOnly))
          existingTime = existingAnchor.readAll().trimmed().toLongLong();
        if (serverTime > existingTime) {
          QSaveFile anchor(anchorPath);
          if (anchor.open(QIODevice::WriteOnly)) {
            anchor.write(QByteArray::number(serverTime));
            anchor.write("\n");
            (void)anchor.commit();
          }
        }
      }
    }
    m_certificate_expires_at =
        object.value(QStringLiteral("notAfter")).toString();
    m_certificate_status = m_certificate_installed
        ? QStringLiteral("Certificate installed: %1").arg(path)
        : QStringLiteral("Certificate issued but local install failed: %1")
              .arg(installError);
    setBusy(false); setStatusText(m_certificate_status); emit statusChanged();
  });
}

void FleetControlLte::setTransmission(const QString& craftId, bool enabled) {
  if (!m_authenticated || m_busy || craftId.isEmpty()) return;
  for (const auto& value : m_crafts) {
    const auto craft = value.toMap();
    if (craft.value("id").toString() != craftId) continue;
    if (!enabled) { saveStreams(craftId, false, false, false); return; }
    for (const auto& entry : m_licenses) {
      const auto license = entry.toMap();
      if (license.value("craftId").toString() != craftId || license.value("status").toString() == "expired") continue;
      const bool telemetry = license.value("mavlinkAllowed").toBool();
      const bool video = license.value("video1Allowed").toBool();
      if (telemetry || video) { saveStreams(craftId, telemetry, video, false); return; }
    }
    setStatusText(QStringLiteral("An active streaming certificate is required"));
    return;
  }
  setStatusText(QStringLiteral("Select an assigned craft first"));
}

void FleetControlLte::saveStreams(const QString& craftId, bool mavlink,
                                  bool video1, bool video2) {
  if (!m_authenticated || m_busy || craftId.isEmpty()) return;
  setBusy(true); setStatusText(QStringLiteral("Updating transmission…"));
  request("PATCH", QStringLiteral("/api/vehicles/%1/streams").arg(QString::fromUtf8(QUrl::toPercentEncoding(craftId))),
          {{QStringLiteral("mavlink"), mavlink},
           {QStringLiteral("video1"), video1},
           {QStringLiteral("video2"), video2}},
          [this, craftId, mavlink, video1, video2](const QJsonObject& object, int, const QString& error) {
    if (!error.isEmpty() || !object.value(QStringLiteral("ok")).toBool()) {
      setBusy(false);
      setStatusText(error.isEmpty() ? QStringLiteral("Stream update failed") : error); return;
    }
    // Update only after the server accepts the change. A subsequent failed
    // account refresh must not leave the button showing the opposite action.
    for (auto& value : m_crafts) {
      auto craft = value.toMap();
      if (craft.value("id").toString() != craftId) continue;
      craft.insert("mavlink", mavlink);
      craft.insert("video1", video1);
      craft.insert("video2", video2);
      value = craft;
    }
    setBusy(false);
    setStatusText(mavlink || video1 || video2 ? QStringLiteral("Transmission enabled") : QStringLiteral("Transmission stopped"));
    emit statusChanged();
  });
}

void FleetControlLte::refreshLocalStatus() {
  QFile file(QStringLiteral("/run/openhd/lte-status.json"));
  if (!file.open(QIODevice::ReadOnly)) return;
  const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
  if (!document.isObject()) return;
  const QJsonObject value = document.object();
  m_configured = value.value(QStringLiteral("configured")).toBool(true);
  m_active = value.value(QStringLiteral("active")).toBool();
  m_upload_kbit = value.value(QStringLiteral("uploadKbit")).toInt();
  m_download_kbit = value.value(QStringLiteral("downloadKbit")).toInt();
  m_configured_max_kbit = value.value(QStringLiteral("configuredMaxKbit")).toInt();
  emit statusChanged();
}

void FleetControlLte::refreshSettingsBackups() {
  if(!m_authenticated||m_busy)return;
  setBusy(true);
  request("GET","/api/settings-backups",{},[this](const QJsonObject& object,int,const QString& error){
    m_settings_backups=object.value("backups").toArray().toVariantList();setBusy(false);
    setStatusText(error.isEmpty()?QStringLiteral("Account backups loaded"):error);emit statusChanged();
  });
}
void FleetControlLte::saveSettingsBackup(const QString& name,const QVariantMap& document) {
  if(!m_authenticated||m_busy||document.isEmpty())return;
  setBusy(true);setStatusText(QStringLiteral("Saving account backup..."));
  request("POST","/api/settings-backups",{{"name",name},{"backup",QJsonObject::fromVariantMap(document)}},[this](const QJsonObject& object,int,const QString& error){
    setBusy(false);setStatusText(error.isEmpty()&&object.value("ok").toBool()?QStringLiteral("Backup saved to your FleetControl account"):error.isEmpty()?QStringLiteral("Backup was not saved"):error);
  });
}
void FleetControlLte::loadSettingsBackup(const QString& id) {
  if(!m_authenticated||m_busy||id.isEmpty())return;
  setBusy(true);setStatusText(QStringLiteral("Downloading account backup..."));
  request("GET","/api/settings-backups/"+QString::fromUtf8(QUrl::toPercentEncoding(id)),{},[this](const QJsonObject& object,int,const QString& error){
    setBusy(false);
    if(!error.isEmpty()||!object.value("backup").isObject()){setStatusText(error.isEmpty()?QStringLiteral("Invalid backup response"):error);return;}
    setStatusText(QStringLiteral("Backup downloaded; check hardware compatibility before restoring"));emit settingsBackupReady(object.value("backup").toObject().toVariantMap());
  });
}
