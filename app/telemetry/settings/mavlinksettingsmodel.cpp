#include "util/settingsbackup.h"
#include "mavlinksettingsmodel.h"
#include "qdebug.h"
#include "documentedparam.h"

#include "../../util/qopenhd.h"
#include "improvedintsetting.h"
#include "improvedstringsetting.h"
#include "tutil/openhd_defines.hpp"

#include <QSettings>
#include <QFile>
#include <QJsonDocument>
#include <QJsonArray>
#include <QVariant>
#include <algorithm>
#include <cmath>

#include "../action/impl/xparam.h"
// Dirty
#include "../models/openhd_core/camera.hpp"
#include "../models/aohdsystem.h"
#include "../models/camerastreammodel.h"
#include "../util/WorkaroundMessageBox.h"

namespace {
QString parameter_group(const QString& id)
{
    if(id.startsWith("DEV_")) return QStringLiteral("DEVOURER");
    if(id.startsWith("AR_")) return QStringLiteral("ARTOSYN");
    if(id.startsWith("MICROHARD_") || id.startsWith("MH_")) return QStringLiteral("MICROHARD");
    if(id.startsWith("TX_POWER") || id.startsWith("TX_PWR")) return QStringLiteral("TX POWER");
    if(id.startsWith("WB_RTX_") || id == QStringLiteral("WB_ENABLE_RETRA")) return QStringLiteral("RETRANSMISSION");
    if(id.startsWith("WB_UDP_")) return QStringLiteral("UDP DATALINK");
    if(id.startsWith("WIFI_") || id.startsWith("ETHERNET") || id.startsWith("HOTSPOT_") ||
       id.startsWith("NW_")) return QStringLiteral("NETWORK");
    if(id.startsWith("V_")) return QStringLiteral("VIDEO");
    return QStringLiteral("GENERAL");
}
}

MavlinkSettingsModel &MavlinkSettingsModel::instanceAirCamera()
{
    static MavlinkSettingsModel* instanceAirCamera=new MavlinkSettingsModel(OHD_SYS_ID_AIR,OHD_COMP_ID_AIR_CAMERA_PRIMARY);
    return *instanceAirCamera;
}

MavlinkSettingsModel &MavlinkSettingsModel::instanceAirCamera2()
{
    static MavlinkSettingsModel instanceAirCamera2{OHD_SYS_ID_AIR, OHD_COMP_ID_AIR_CAMERA_SECONDARY};
    return instanceAirCamera2;
}

MavlinkSettingsModel &MavlinkSettingsModel::instanceAir()
{
    static MavlinkSettingsModel* instanceAir=new MavlinkSettingsModel(OHD_SYS_ID_AIR,OHD_COMP_ID_LINK_PARAM);
    return *instanceAir;
}
MavlinkSettingsModel &MavlinkSettingsModel::instanceGround()
{
    static MavlinkSettingsModel* instanceGround=new MavlinkSettingsModel(OHD_SYS_ID_GROUND,OHD_COMP_ID_LINK_PARAM);
    return *instanceGround;
}

bool MavlinkSettingsModel::system_is_alive()
{
    if (m_simulation) return true;
    if(m_sys_id==OHD_SYS_ID_AIR){
        return AOHDSystem::instanceAir().is_alive();
    }
    return AOHDSystem::instanceGround().is_alive();
}


bool MavlinkSettingsModel::is_param_whitelisted(const std::string param_id)const
{
    QSettings settings;
    const auto dev_show_whitelisted_params =settings.value("dev_show_whitelisted_params", false).toBool();
    if(dev_show_whitelisted_params){
        // no param whitelisted
        return false;
    }
    if(param_id.empty()){
        return false;
    }
    auto starts_with = [&param_id](const std::string& prefix) {
        return param_id.rfind(prefix, 0) == 0;
    };
    // Hide detailed per-card and diagnostic parameters in normal mode.
    if(starts_with("TX_POWER_I_") || starts_with("TX_POWER_IA_") ||
       starts_with("TX_POWER_MW_") || starts_with("TX_POWER_MWA_") ||
       starts_with("CARD_TYPE_")) {
        return true;
    }
    if(param_id == "WB_N_CARDS" || param_id == "WB_N_RX_CARDS"){
        return true;
    }
    return DocumentedParam::is_param_whitelisted(param_id,m_sys_id,m_comp_id);
}

MavlinkSettingsModel::MavlinkSettingsModel(uint8_t sys_id,uint8_t comp_id,QObject *parent)
    : QAbstractListModel(parent),m_sys_id(sys_id),m_comp_id(comp_id)
{
    qRegisterMetaType<MavlinkSettingsModel::ParamIntEnum>("ParamIntEnum");
    qRegisterMetaType<MavlinkSettingsModel::ParamStringEnum>("ParamStringEnum");

    qRegisterMetaType<MavlinkSettingsModel::QtParamValue>("QtParamValue");
    qRegisterMetaType<MavlinkSettingsModel::QtParamSet>("QtParamSet");
    connect(&QOpenHD::instance(), &QOpenHD::debugMenuPreviewLevelChanged,
            this, &MavlinkSettingsModel::refresh_debug_preview);
    if (QOpenHD::instance().debugMenuPreview()) refresh_debug_preview();
    //m_data.push_back({"VIDEO_WIDTH",0});
    //m_data.push_back({"VIDEO_HEIGHT",1});
    //m_data.push_back({"VIDEO_FPS",1});
    connect(this, &MavlinkSettingsModel::signal_ui_thread_replace_param_set, this, &MavlinkSettingsModel::ui_thread_replace_param_set);
    //
    //connect(this, &MavlinkSettingsModel::signalCallResultCb, this, &MavlinkSettingsModel::do_not_call_me_signalCallResultCb);
}

const QVector<MavlinkSettingsModel::SettingData>& MavlinkSettingsModel::display_data() const
{
    return !m_simulation && QOpenHD::instance().debugMenuPreview() ? m_preview_data : m_data;
}

int MavlinkSettingsModel::metadata_sys_id() const
{
    return m_simulation ? -int(m_sys_id) : QOpenHD::instance().debugMenuPreview() ? -1 : m_sys_id;
}

int MavlinkSettingsModel::metadata_comp_id() const
{
    return !m_simulation && QOpenHD::instance().debugMenuPreview() ? -1 : m_comp_id;
}

void MavlinkSettingsModel::refresh_debug_preview()
{
    if (m_simulation) return;
    beginResetModel();
    m_preview_data.clear();
    if (QOpenHD::instance().debugMenuPreview()) {
        QFile file(QStringLiteral(":/settings/catalog.json"));
        if (file.open(QIODevice::ReadOnly)) {
            const auto settings = QJsonDocument::fromJson(file.readAll()).object()["settings"].toArray();
            for (const auto& value : settings) {
                const auto entry = value.toObject();
                if (QOpenHD::instance().debugMenuPreviewLevel() < 2 &&
                    entry["id"].toString() != "FC_FW_INFO" && entry["id"].toString() != "FC_FW_EVID" &&
                    (entry["hidden"].toBool() || DocumentedParam::is_param_whitelisted(
                         entry["id"].toString().toStdString(), -1, -1))) continue;
                SettingData row;
                row.unique_id = entry["id"].toString();
                const auto choices = entry["choices"].toArray();
                if (entry["type"] == "string")
                    row.value = (choices.isEmpty() ? QString{} : choices.first().toObject()["value"].toString()).toStdString();
                else
                    row.value = int32_t(choices.isEmpty() ? entry["minimum"].toInt(0) : choices.first().toObject()["value"].toInt());
                m_preview_data.append(row);
            }
        }
        m_preview_data.append({"CAMERA_TYPE", int32_t(0)});
        if (QOpenHD::instance().debugMenuPreviewLevel() == 2)
            m_preview_data.append({"SENSOR_MODE", std::string("Automatic")});
        // Optional features not yet present in the bundled metadata catalog.
        for (const auto& id : {"AUDIO_GAIN", "AUDIO_EXAMPLE", "ADSB_ENABLE", "WB_DEV_LOGS",
                "LOG_OPENHD", "LOG_MAVLINK", "WB_UDP_ENABLE", "WB_UDP_FEC", "WB_UDP_BUDGET",
                "WB_UDP_MAX_KBPS", "WB_UDP_IN_PORT", "WB_UDP_OUT_PORT", "WFB_LINK_EN", "ETH_LINK_EN"}) {
            if (QOpenHD::instance().debugMenuPreviewLevel() < 2 &&
                (QString::fromLatin1(id).startsWith("LOG_") || QString::fromLatin1(id) == "WB_DEV_LOGS")) continue;
            m_preview_data.append({QString::fromLatin1(id), int32_t(0)});
        }
    }
    endResetModel();
    set_update_count(m_update_count + 1);
}

bool MavlinkSettingsModel::is_air_or_cam_param_busy()
{
    if(MavlinkSettingsModel::instanceAir().is_x_busy()){
        return true;
    }
    if(MavlinkSettingsModel::instanceAirCamera().is_x_busy()){
        return true;
    }
    if(MavlinkSettingsModel::instanceAirCamera2().is_x_busy()){
        return true;
    }
    return false;
}

void MavlinkSettingsModel::set_ready()
{
    m_is_ready=true;
}

void MavlinkSettingsModel::on_unit_gone()
{
    ++m_session;
    set_settings_current(false);
}

bool MavlinkSettingsModel::is_x_busy()
{
    return m_is_currently_busy;
}

void MavlinkSettingsModel::ensure_parameters_available(bool even_if_fetched)
{
    if (m_simulation) return;
    if (QOpenHD::instance().debugMenuPreview()) return;
    // Reading again on its own is an auto-fetch as well
    if (even_if_fetched && QSettings().value("dev_disable_autofetch",false).toBool()) return;
    if ((m_has_params_fetched && !even_if_fetched) || !m_is_ready || m_is_currently_busy || !system_is_alive()) return;
    const auto& ground = AOHDSystem::instanceGround();
    if (ground.is_alive() && ground.link_operation() != 0) return;
    if (m_sys_id == OHD_SYS_ID_AIR && ground.tx_operating_mode() == 1) return;
    if (MavlinkSettingsModel::is_air_or_cam_param_busy() ||
        MavlinkSettingsModel::instanceGround().is_x_busy()) return;
    const auto now = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
    if (now < m_next_auto_fetch_ms.load()) return;
    try_refetch_all_parameters_async(false);
}

void MavlinkSettingsModel::try_refetch_all_parameters_async(bool log_result)
{
    if (m_simulation) return;
    if (QOpenHD::instance().debugMenuPreview()) return;
    qDebug()<<"MavlinkSettingsModel::try_fetch_all_parameters()";
    if(!m_is_ready){
        // not discovered yet
        if(log_result){
            QOpenHD::instance().show_toast("OHD System not found",false);
        }
        return;
    }
    if(m_is_currently_busy){
        if(log_result){
            QOpenHD::instance().show_toast("Busy, please try again later",false);
        }
        return;
    }
    m_next_auto_fetch_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count() + 30000;
    m_is_currently_busy=true;
    set_ui_is_busy(true);
    set_curr_get_all_progress_perc(0);
    refresh_metadata_async();
    auto cb=[this,log_result,session=m_session.load()](XParam::GetAllParamResult result){
        // Leave a quiet interval after completion, including a long timeout.
        m_next_auto_fetch_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count() + 30000;
        if(result.success){
            const auto param_set=result.param_set;
            remove_and_replace_param_set(param_set,session);
            if(log_result){
                QOpenHD::instance().show_toast("Fetch all parameters success",false);
            }
            set_has_params_fetched(true);
        }else{
            if(log_result){
                QOpenHD::instance().show_toast("Fetch all parameters failed",true);
            }
        }
        m_is_currently_busy=false;
        set_ui_is_busy(false);
    };
    auto cb_progress=[this](float progress){
        const int progress_int=std::lroundf(progress);
        set_curr_get_all_progress_perc(progress_int);
    };
    const auto command=XParam::create_cmd_get_all(m_sys_id,m_comp_id);
    XParam::instance().try_get_param_all_async(command,cb,cb_progress);
}

void MavlinkSettingsModel::refresh_metadata_async()
{
    XParam::instance().try_get_metadata_async(m_sys_id,m_comp_id,[this](bool ok){
        if(ok) QMetaObject::invokeMethod(this,[this]{
            for(int row=m_data.size()-1;row>=0;--row)
                if(DocumentedParam::metadata(m_data[row].unique_id.toStdString(),m_sys_id,m_comp_id).isEmpty()) removeData(row);
            m_hidden_data.erase(std::remove_if(m_hidden_data.begin(),m_hidden_data.end(),[this](const auto& entry){
                return DocumentedParam::metadata(entry.unique_id.toStdString(),m_sys_id,m_comp_id).isEmpty();
            }),m_hidden_data.end());
            if(!QOpenHD::instance().debugMenuPreview() && !m_data.empty()) emit dataChanged(index(0),index(m_data.size()-1));
            set_update_count(m_update_count+1);
        },Qt::QueuedConnection);
    });
}

std::string MavlinkSettingsModel::set_param_result_as_string(const SetParamResult &res)
{
    if(res==SetParamResult::NO_CONNECTION)return "NO_CONNECTION";
    if(res==SetParamResult::VALUE_UNSUPPORTED)return "VALUE_UNSUPPORTED";
    if(res==SetParamResult:: SUCCESS)return " SUCCESS";
    return "UNKNOWN";
}

MavlinkSettingsModel::SetParamResult MavlinkSettingsModel::try_set_param_int_impl(const QString param_id, int value)
{
    if (QOpenHD::instance().debugMenuPreview()) return SetParamResult::VALUE_UNSUPPORTED;
    auto command=XParam::create_cmd_set_int(m_sys_id,m_comp_id,param_id.toStdString(),value);
    m_is_currently_busy=true;
    const auto result=XParam::instance().try_set_param_blocking(command);
    m_is_currently_busy=false;
    return result ? SetParamResult::SUCCESS : SetParamResult::NO_CONNECTION;
}

MavlinkSettingsModel::SetParamResult MavlinkSettingsModel::try_set_param_string_impl(const QString param_id,QString value)
{
    if (QOpenHD::instance().debugMenuPreview()) return SetParamResult::VALUE_UNSUPPORTED;
    auto command=XParam::create_cmd_set_string(m_sys_id,m_comp_id,param_id.toStdString(),value.toStdString());
    m_is_currently_busy=true;
    const auto result=XParam::instance().try_set_param_blocking(command);
    m_is_currently_busy=false;
    return result ? SetParamResult::SUCCESS : SetParamResult::NO_CONNECTION;
}

void MavlinkSettingsModel::try_set_param_int_async(const QString param_id, int value,bool log_result)
{
    if (m_simulation) { emit parameterWriteFinished(param_id, setSimulationValue(param_id, value)); return; }
    if (QOpenHD::instance().debugMenuPreview()) { emit parameterWriteFinished(param_id, false); return; }
    if(m_is_currently_busy){
        qDebug()<<"BUSY";
        finalize_update_param(param_id,static_cast<int32_t>(value),false,log_result);
        return;
    }
    auto command=XParam::create_cmd_set_int(m_sys_id,m_comp_id,param_id.toStdString(),value);
    m_is_currently_busy=true;
    set_ui_is_busy(true);
    XParam::SET_PARAM_RESULT_CB imp_cb=[this,value,param_id,log_result](XParam::SetParamResult result){
       if(result.is_accepted()){
           // success, update the cached param
           MavlinkSettingsModel::SettingData tmp{param_id,value};
           updateData(std::nullopt,tmp);
       }else{
           // FAILURE
       }
       qDebug()<<"Result:"<<m_comp_id<<":"<<result.is_accepted();
       m_is_currently_busy=false;
       set_ui_is_busy(false);
       finalize_update_param(param_id,static_cast<int32_t>(value),result.is_accepted(),log_result);
       if (result.is_accepted() && (param_id == "RK_CAM_MODE" || param_id == "ARDUCAM_HDR")) {
           // Mode switches also change output dimensions/FPS; read their values
           // after releasing XParam's mutex, instead of displaying stale data.
           QMetaObject::invokeMethod(this, [this]() {
               try_refetch_all_parameters_async(false);
           }, Qt::QueuedConnection);
       }
    };
    if (!XParam::instance().try_set_param_async(command,imp_cb,nullptr,std::chrono::milliseconds(300),10))
        imp_cb(XParam::SetParamResult{});
}

bool MavlinkSettingsModel::requires_camera_resolution_reboot(const QString& value)
{
    if(m_sys_id != OHD_SYS_ID_AIR ||
       (m_comp_id != OHD_COMP_ID_AIR_CAMERA_PRIMARY && m_comp_id != OHD_COMP_ID_AIR_CAMERA_SECONDARY) ||
       AOHDSystem::instanceAir().ohd_platform_type() != X_PLATFORM_TYPE_ROCKCHIP_RK3566_RADXA_ZERO3W ||
       value.section('@', 1, 1).toInt() != 120){
        return false;
    }
    const auto camera_type = param_int_exists("CAMERA_TYPE")
        ? get_cached_int("CAMERA_TYPE")
        : CameraStreamModel::instance(m_comp_id == OHD_COMP_ID_AIR_CAMERA_SECONDARY ? 1 : 0).camera_type();
    return camera_type == X_CAM_TYPE_ROCK_3_IMX708 &&
           get_cached_string("RESOLUTION_FPS").section('@', 1, 1).toInt() != 120;
}

void MavlinkSettingsModel::try_set_param_string_async(const QString param_id,QString value,bool log_result)
{
    if (m_simulation) { emit parameterWriteFinished(param_id, setSimulationValue(param_id, value)); return; }
    if (QOpenHD::instance().debugMenuPreview()) { emit parameterWriteFinished(param_id, false); return; }
    if(!m_is_currently_busy && param_id == "RESOLUTION_FPS" && requires_camera_resolution_reboot(value)){
        if(m_pending_camera_resolution) return;
        m_pending_camera_resolution = PendingCameraResolution{value, get_cached_string(param_id), log_result};
        emit cameraResolutionRebootConfirmationRequested();
        return;
    }
    send_param_string_async(param_id,value,log_result);
}

void MavlinkSettingsModel::finish_camera_resolution_reboot_confirmation(bool accepted)
{
    if(!m_pending_camera_resolution) return;
    const auto request = *m_pending_camera_resolution;
    m_pending_camera_resolution.reset();
    const QString id = QStringLiteral("RESOLUTION_FPS");
    if(!accepted || !system_is_alive() || !has_params_fetched() ||
       QOpenHD::instance().debugMenuPreview() ||
       get_cached_string(id) != request.previous || !requires_camera_resolution_reboot(request.value)){
        emit parameterWriteFinished(id, false);
        return;
    }
    send_param_string_async(id, request.value, request.log_result);
}

void MavlinkSettingsModel::send_param_string_async(const QString& param_id,const QString& value,bool log_result)
{
    if(m_is_currently_busy){
        qDebug()<<"BUSY";
        finalize_update_param(param_id,value.toStdString(),false,log_result);
        return;
    }
     auto command=XParam::create_cmd_set_string(m_sys_id,m_comp_id,param_id.toStdString(),value.toStdString());
     m_is_currently_busy=true;
     set_ui_is_busy(true);
     XParam::SET_PARAM_RESULT_CB imp_cb=[this,value,param_id,log_result](XParam::SetParamResult result){
        if(result.is_accepted()){
            // success, update the cached param
            MavlinkSettingsModel::SettingData tmp{param_id,value.toStdString()};
            updateData(std::nullopt,tmp);
        }else{
            // FAILURE
        }
        qDebug()<<"Result:"<<m_comp_id<<":"<<result.is_accepted();
        m_is_currently_busy=false;
        set_ui_is_busy(false);
        finalize_update_param(param_id,value.toStdString(),result.is_accepted(),log_result);
        if(result.is_accepted() && param_id == "RESOLUTION_FPS"){
            // Resolution can reset SENSOR_MODE on the air unit. Read back the
            // actual values after leaving XParam's callback and its mutex.
            QMetaObject::invokeMethod(this, [this]() {
                if(param_string_exists("SENSOR_MODE"))
                    try_refetch_all_parameters_async(false);
            }, Qt::QueuedConnection);
        }
     };
     if (!XParam::instance().try_set_param_async(command,imp_cb,nullptr,std::chrono::milliseconds(300),10))
         imp_cb(XParam::SetParamResult{});
}

QVariantMap MavlinkSettingsModel::backup_parameters() const
{
    QVariantMap result;
    if (m_simulation || QOpenHD::instance().debugMenuPreview()) return result;
    const auto add = [this,&result](const SettingData& item) {
        if (!SettingsBackup::restorableParameter(item.unique_id) || get_ui_metadata(item.unique_id).value("readOnly").toBool()) return;
        if (std::holds_alternative<int32_t>(item.value)) result.insert(item.unique_id,std::get<int32_t>(item.value));
        else result.insert(item.unique_id,QString::fromStdString(std::get<std::string>(item.value)));
    };
    for (const auto& item:m_data) add(item);
    for (const auto& item:m_hidden_data) add(item);
    return result;
}
QString MavlinkSettingsModel::request_backup_restore(QString id,QVariant value)
{
    if (m_simulation || QOpenHD::instance().debugMenuPreview()) return QStringLiteral("Restore is disabled in simulation or preview.");
    if (!system_is_alive() || !m_has_params_fetched || m_is_currently_busy) return QStringLiteral("Settings source is disconnected, incomplete or busy.");
    if (!SettingsBackup::restorableParameter(id) || get_ui_metadata(id).value("readOnly").toBool() || (!param_int_exists(id) && !param_string_exists(id))) return QStringLiteral("Setting is unavailable or read-only.");
    if (param_int_exists(id)) {
        if (value.userType()==QMetaType::QString) return QStringLiteral("Incorrect parameter type.");
        try_set_param_int_async(id,value.toInt(),false);
    } else {
        if (value.userType()!=QMetaType::QString) return QStringLiteral("Incorrect parameter type.");
        try_set_param_string_async(id,value.toString(),false);
    }
    return {};
}

QString MavlinkSettingsModel::try_update_parameter_int(const QString param_id,int value)
{
    if (m_simulation) return setSimulationValue(param_id, value) ? QString() : QStringLiteral("Unsupported simulated setting");
    if (QOpenHD::instance().debugMenuPreview()) return QStringLiteral("Menu preview: parameter writes disabled");
    qDebug()<<"try_update_parameter_int:"<<param_id<<","<<value;
    const auto result=try_set_param_int_impl(param_id,value);
    if(result==SetParamResult::SUCCESS){
        MavlinkSettingsModel::SettingData tmp{param_id,value};
        updateData(std::nullopt,tmp);
        return "";
    }
    qDebug()<<"Failure code:"<<set_param_result_as_string(result).c_str();
    if(result==SetParamResult::VALUE_UNSUPPORTED){
        std::stringstream ss;
        ss<<"Your HW does not support "<<param_id.toStdString()<<"="<<value;
        return ss.str().c_str();
    }
    if(result==SetParamResult::NO_CONNECTION){
        return "Update failed,try again";
    }
    return "Update failed, unknown error";
}

QString MavlinkSettingsModel::try_update_parameter_string(const QString param_id,QString value)
{
    if (m_simulation) return setSimulationValue(param_id, value) ? QString() : QStringLiteral("Unsupported simulated setting");
    if (QOpenHD::instance().debugMenuPreview()) return QStringLiteral("Menu preview: parameter writes disabled");
    qDebug()<<"try_update_parameter_string:"<<param_id<<","<<value;
    const auto result=try_set_param_string_impl(param_id,value);
    if(result==SetParamResult::SUCCESS){
        MavlinkSettingsModel::SettingData tmp{param_id,value.toStdString()};
        updateData(std::nullopt,tmp);
        return "";
    }
    qDebug()<<"Failure code:"<<set_param_result_as_string(result).c_str();
    if(result==SetParamResult::VALUE_UNSUPPORTED){
        std::stringstream ss;
        ss<<"Your HW does not support "<<param_id.toStdString()<<"="<<value.toStdString();
        return ss.str().c_str();
    }
    if(result==SetParamResult::NO_CONNECTION){
        return "Update failed,try again";
    }
    return "Update failed, unknown error";
}

int MavlinkSettingsModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid())
        return 0;

    return display_data().count();
}

QVariant MavlinkSettingsModel::data(const QModelIndex &index, int role) const
{
    if ( !index.isValid() )
        return QVariant();

    if (index.row() < 0 || index.row() >= display_data().size()) return QVariant();
    const auto& data = display_data().at(index.row());
    if ( role == UniqueIdRole ){
        return data.unique_id;
    }
    else if ( role == ValueRole ){
        if(std::holds_alternative<int32_t>(data.value)){
            return std::get<int32_t>(data.value);
        }
        // We have either string or int, but assert to make it clear to someone reading the code
        assert(std::holds_alternative<std::string>(data.value));
        return QString(std::get<std::string>(data.value).c_str());
   } else if (role==ExtraValueRole){
        if(std::holds_alternative<int>(data.value)){
            if(data.unique_id=="CAMERA_TYPE"){
                auto value=std::get<int>(data.value);
                XCamera tmp{value,0,0};
                return tmp.cam_type_as_verbose_string().c_str();
            }
            auto value=std::get<int>(data.value);
            return int_enum_get_readable(data.unique_id,value);
        }
        // We only support int and string
        assert(std::holds_alternative<std::string>(data.value));
        auto value=std::get<std::string>(data.value);
        return string_enum_get_readable(data.unique_id,value.c_str());
    } else if (role==ValueTypeRole){
        if(std::holds_alternative<int>(data.value)){
            return 0;
        }
        return 1;
    } else if(role == ShortDescriptionRole){
        QString ret=DocumentedParam::get_short_description(data.unique_id.toStdString(),metadata_sys_id(),metadata_comp_id()).c_str();
        return ret;
    } else if(role ==ReadOnlyRole){
        if(data.unique_id=="CAMERA_TYPE" && AOHDSystem::instanceAir().ohd_platform_type()==30){
            // X20 - camera type is not changeable by the user
            return true;
        }
        return DocumentedParam::read_only(data.unique_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    }else if(role == WhitelistedRole){
        return DocumentedParam::is_param_whitelisted(data.unique_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    }else if(role == GroupRole){
        return DocumentedParam::metadata(data.unique_id.toStdString(),metadata_sys_id(),metadata_comp_id())["group"].toString(parameter_group(data.unique_id));
    }
    else
        return QVariant();
}

QHash<int, QByteArray> MavlinkSettingsModel::roleNames() const
{
    static QHash<int, QByteArray> mapping {
        {UniqueIdRole, "unique_id"},
        {ValueRole, "value"},
        {ExtraValueRole, "extraValue"},
        {ValueTypeRole,"valueType"},
        {ShortDescriptionRole,"shortDescription"},
        {ReadOnlyRole,"read_only"},
        {WhitelistedRole,"whitelisted"},
        {GroupRole,"group"}
    };
    return mapping;
}


void MavlinkSettingsModel::removeData(int row)
{
    if (row < 0 || row >= m_data.count())
        return;

    if (!QOpenHD::instance().debugMenuPreview()) beginRemoveRows(QModelIndex(), row, row);
    m_data.removeAt(row);
    if (!QOpenHD::instance().debugMenuPreview()) endRemoveRows();
}


void MavlinkSettingsModel::updateData(std::optional<int> row_opt, SettingData new_data)
{
    perform_dirty_actions(new_data);
    for (auto& hidden : m_hidden_data) {
        if (hidden.unique_id == new_data.unique_id) {
            hidden = new_data;
            return;
        }
    }
    int row=-1;
    if(row_opt.has_value()){
        row=row_opt.value();
    }else{
        // We need to find the row index for the given string id
        for(int i=0;i<m_data.size();i++){
            if(m_data.at(i).unique_id==new_data.unique_id){
                row=i;
                break;
            }
        }
    }
    if (row < 0 || row >= m_data.count()){
         // Param does not exst
         return;
    }
    if(m_data.at(row).unique_id!=new_data.unique_id){
        qDebug()<<"Argh";
        return;
    }
    m_data[row]=new_data;
    QModelIndex topLeft = createIndex(row,0);
    if (!QOpenHD::instance().debugMenuPreview()) emit dataChanged(topLeft, topLeft);
}

void MavlinkSettingsModel::addData(MavlinkSettingsModel::SettingData data)
{
    perform_dirty_actions(data);
    if(is_param_whitelisted(data.unique_id.toStdString())){
        // Hide generic rows without discarding values used by Link controls.
        m_hidden_data.push_back(data);
        return;
    }
    if (!QOpenHD::instance().debugMenuPreview()) beginInsertRows(QModelIndex(), rowCount(), rowCount());
    m_data.push_back(data);
    if (!QOpenHD::instance().debugMenuPreview()) endInsertRows();
}

QString MavlinkSettingsModel::int_enum_get_readable(QString param_id, int value)const
{
    auto as_enum=DocumentedParam::int_param_to_enum_string_if_known(param_id.toStdString(),value,metadata_sys_id(),metadata_comp_id());
    if(as_enum.has_value()){
        return QString(as_enum.value().c_str());
    }
    std::stringstream ss;
    ss<<"{"<<value<<"}";
    return QString(ss.str().c_str());
}

QString MavlinkSettingsModel::string_enum_get_readable(QString param_id,QString value) const
{
    auto as_enum=DocumentedParam::string_param_to_enum_string_if_known(param_id.toStdString(),value.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(as_enum.has_value()){
        return QString(as_enum.value().c_str());
    }
    std::stringstream ss;
    ss<<"{"<<value.toStdString()<<"}";
    return QString(ss.str().c_str());
}

bool MavlinkSettingsModel::int_param_has_min_max(QString param_id) const
{
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        // min max is a requirement for int param
        return true;
    }
    return false;
}

int MavlinkSettingsModel::int_param_get_min_value(QString param_id)const
{
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        return improved_opt->min_value_int;
    }
    return 2147483647;
}

QStringList MavlinkSettingsModel::param_ids() const
{
    QStringList result;
    result.reserve(display_data().size());
    for(const auto& item : display_data()) result.push_back(item.unique_id);
    return result;
}

int MavlinkSettingsModel::int_param_get_max_value(QString param_id)const
{
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        return improved_opt->max_value_int;
    }
    return -2147483648;
}

bool MavlinkSettingsModel::int_param_has_enum_keys_values(QString param_id)const
{
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        if(improved_opt->has_enum_mapping()){
            return true;
        }
    }
    return false;
}

QStringList MavlinkSettingsModel::int_param_get_enum_keys(QString param_id) const
{
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        const auto improved=improved_opt.value();
        if(improved.has_enum_mapping()){
            return improved.int_enum_keys();
        }
        qDebug()<<"Error no enum mapping for this int param";
    }else{
        qDebug()<<"Error not an int param";
    }
    QStringList ret{"Err(0)"};
    return ret;
}

QList<int> MavlinkSettingsModel::int_param_get_enum_values(QString param_id) const
{
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        const auto improved=improved_opt.value();
        if(improved.has_enum_mapping()){
            return improved.int_enum_values();
        }
    }
    qDebug()<<"Error no enum mapping for this int param";
    QList<int> ret{0};
    return ret;
}

MavlinkSettingsModel::ParamIntEnum MavlinkSettingsModel::int_param_get_enum(QString param_id) const
{
    ParamIntEnum ret{false,{},{}};
    const auto improved_opt=DocumentedParam::get_improved_for_int(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        auto improved=improved_opt.value();
        ret.values=improved.int_enum_values();
        ret.keys=improved.int_enum_keys();
        ret.valid=true;
        return ret;
    }
    qDebug()<<"Error no enum mapping for this int param";
    return ret;
}


bool MavlinkSettingsModel::string_param_has_enum(QString param_id) const
{
    const auto improved_opt=DocumentedParam::get_improved_for_string(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        return !improved_opt->enum_keys().isEmpty();
    }
    return false;
}

QStringList MavlinkSettingsModel::string_param_get_enum_keys(QString param_id) const
{
    const auto improved_opt=DocumentedParam::get_improved_for_string(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        return improved_opt->enum_keys();
    }
    qDebug()<<"Error no enum mapping for this int param";
    QStringList ret{"ERROR_KEYS"};
    return ret;
}

QStringList MavlinkSettingsModel::string_param_get_enum_values(QString param_id) const
{
    const auto improved_opt=DocumentedParam::get_improved_for_string(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        return improved_opt->enum_values();
    }
    qDebug()<<"Error no enum mapping for this int param";
    QStringList ret{"ERROR_VALUES"};
    return ret;
}

MavlinkSettingsModel::ParamStringEnum MavlinkSettingsModel::string_param_get_enum(QString param_id) const
{
    ParamStringEnum ret{false,{},{}};
    const auto improved_opt=DocumentedParam::get_improved_for_string(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if(improved_opt.has_value()){
        auto improved=improved_opt.value();
        ret.values=improved.enum_values();
        ret.keys=improved.enum_keys();
        ret.valid=true;
        return ret;
    }
    qDebug()<<"Error no enum mapping for this int param";
    return ret;
}

QString MavlinkSettingsModel::get_warning_before_safe(const QString param_id)
{
    if(param_id=="V_OS_CAM_CONFIG"){
        return "WARNING: Changing this parameter will reboot the Air Unit";
    }
    return "";
}

bool MavlinkSettingsModel::get_param_requires_manual_reboot(QString param_id)
{
    return DocumentedParam::requires_reboot(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
}

bool MavlinkSettingsModel::param_int_exists(QString param_id)
{
    if(!m_simulation && !QOpenHD::instance().debugMenuPreview() && DocumentedParam::has_device_metadata(metadata_sys_id(),metadata_comp_id()) && DocumentedParam::metadata(param_id.toStdString(),metadata_sys_id(),metadata_comp_id()).isEmpty()) return false;
    for (const auto& tmp : (!m_simulation && QOpenHD::instance().debugMenuPreview() ? QVector<SettingData>{} : m_hidden_data))
        if (tmp.unique_id == param_id && std::holds_alternative<int>(tmp.value)) return true;
    //qDebug()<<"Size:"<<m_data.size();
    for(const auto& tmp:display_data()){
        //qDebug()<<tmp.unique_id;
        if(tmp.unique_id==param_id && std::holds_alternative<int>(tmp.value)){
            return true;
        }
    }
    // This is a feature probe used by dynamic QML. Missing optional parameters
    // are expected and must not flood the runtime log.
    return false;
}

bool MavlinkSettingsModel::param_string_exists(QString param_id)
{
    if(!m_simulation && !QOpenHD::instance().debugMenuPreview() && DocumentedParam::has_device_metadata(metadata_sys_id(),metadata_comp_id()) && DocumentedParam::metadata(param_id.toStdString(),metadata_sys_id(),metadata_comp_id()).isEmpty()) return false;
    for (const auto& tmp : (!m_simulation && QOpenHD::instance().debugMenuPreview() ? QVector<SettingData>{} : m_hidden_data))
        if (tmp.unique_id == param_id && std::holds_alternative<std::string>(tmp.value)) return true;
    for(const auto& tmp:display_data()){
        if(tmp.unique_id==param_id && std::holds_alternative<std::string>(tmp.value)){
            return true;
        }
    }
    // This is a feature probe used by dynamic QML. Missing optional parameters
    // are expected and must not flood the runtime log.
    return false;
}

int MavlinkSettingsModel::get_cached_int(QString param_id)
{
    for (const auto& tmp : (!m_simulation && QOpenHD::instance().debugMenuPreview() ? QVector<SettingData>{} : m_hidden_data))
        if (tmp.unique_id == param_id && std::holds_alternative<int>(tmp.value)) return std::get<int>(tmp.value);
    for(const auto& tmp:display_data()){
        if(tmp.unique_id.compare(param_id)==0 && std::holds_alternative<int>(tmp.value)){
            return std::get<int>(tmp.value);
        }
    }
    qDebug()<<param_id<<" NOT FOUND";
    return -1;
}

QString MavlinkSettingsModel::get_cached_string(QString param_id)
{
    for (const auto& tmp : (!m_simulation && QOpenHD::instance().debugMenuPreview() ? QVector<SettingData>{} : m_hidden_data))
        if (tmp.unique_id == param_id && std::holds_alternative<std::string>(tmp.value)) return QString::fromStdString(std::get<std::string>(tmp.value));
    for(const auto& tmp:display_data()){
        if(tmp.unique_id.compare(param_id)==0 && std::holds_alternative<std::string>(tmp.value)){
            return std::get<std::string>(tmp.value).c_str();
        }
    }
    qDebug()<<param_id<<" NOT FOUND";
    return "";
}

void MavlinkSettingsModel::remove_and_replace_param_set(const std::vector<mavlink_param_ext_value_t> &param_set,int session)
{
    // We might not be called from the UI thread, which is why we do the signal hoop to schedule something on
    // the UI thread
    const auto parsed_param_set=XParam::parse_server_param_set(param_set);
    QtParamSet qt_param_set{};
    qt_param_set.session=session;
    for(const auto& param:parsed_param_set){
        if(DocumentedParam::has_device_metadata(m_sys_id,m_comp_id) && DocumentedParam::metadata(param.param_id,m_sys_id,m_comp_id).isEmpty()) continue;
        if(param.int_param.has_value()){
            auto tmp=QtParamValue{param.param_id.c_str(),param.int_param.value(),0};
            qt_param_set.param_set.push_back(tmp);
        }else if(param.string_param.has_value()){
            auto tmp=QtParamValue{param.param_id.c_str(),param.string_param->c_str(),1};
            qt_param_set.param_set.push_back(tmp);
        }
    }
    emit signal_ui_thread_replace_param_set(qt_param_set);
}

void MavlinkSettingsModel::ui_thread_replace_param_set(QtParamSet qt_param_set)
{
    // A late answer of a unit that went away must not replace the settings of the connected one
    if(qt_param_set.session!=m_session && m_settings_current) return;
    m_hidden_data.clear();
    qDebug()<<"Replacing full param set, previous size:"<<rowCount()<<" new size:"<<qt_param_set.param_set.size();
    // first, remove anything the QT model has cached
    while(!m_data.isEmpty()){
        removeData(m_data.size()-1);
    }
    qDebug()<<"Done removing old params";
    auto sorted_params=qt_param_set.param_set;
    std::stable_sort(sorted_params.begin(), sorted_params.end(), [](const auto& lhs,const auto& rhs){
        const auto lhs_group=parameter_group(lhs.param_id);
        const auto rhs_group=parameter_group(rhs.param_id);
        if(lhs_group==rhs_group) return lhs.param_id<rhs.param_id;
        return lhs_group<rhs_group;
    });
    for(int i=0;i<sorted_params.size();i++){
        const auto param=sorted_params[i];
        const QString param_id=param.param_id;
        std::variant<int32_t,std::string> param_value;
        if(param.type==0){
            int32_t value=param.param_value.value<int>();
            param_value=value;
        }else{
            QString value=param.param_value.value<QString>();
            param_value=value.toStdString();
        }
        MavlinkSettingsModel::SettingData data{param_id,param_value};
        addData(data);
    }
    // QML helpers such as param_int_exists() are functions, so bindings cannot
    // observe the row insertions themselves. Notify them after a full fetch has
    // populated the cache. Without this, plugin-status bindings can remain at
    // the value calculated while the model was still empty.
    set_update_count(m_update_count+1);
    if(qt_param_set.session==m_session) set_settings_current(true);
}

QVariantMap MavlinkSettingsModel::get_ui_metadata(QString param_id) const
{
    QVariantMap result;
    if (DocumentedParam::is_camera_setting(param_id)) {
        result.insert("cameraOnly",true);
        result.insert("cameraCategory",DocumentedParam::camera_setting_category(param_id));
        int cameraType = -1;
        for (const auto& entry : display_data())
            if (entry.unique_id == "CAMERA_TYPE" && std::holds_alternative<int>(entry.value)) cameraType = std::get<int>(entry.value);
        for (const auto& entry : m_hidden_data)
            if (entry.unique_id == "CAMERA_TYPE" && std::holds_alternative<int>(entry.value)) cameraType = std::get<int>(entry.value);
        const bool supported = (m_comp_id == 100 || m_comp_id == 101) &&
            DocumentedParam::camera_setting_supported(param_id,cameraType,m_simulation ? -1 : AOHDSystem::instanceAir().ohd_platform_type());
        result.insert("cameraSupported",supported);
    }
    result.insert("fromDevice",DocumentedParam::has_device_metadata(metadata_sys_id(),metadata_comp_id()));
    bool exists=false;
    for(const auto& entry:display_data()) if(entry.unique_id==param_id) exists=true;
    for(const auto& entry:m_hidden_data) if(entry.unique_id==param_id) exists=true;
    if(!exists){ result.insert("control","unsupported"); return result; }
    const auto documented = DocumentedParam::find_param(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    const auto resolved=DocumentedParam::metadata(param_id.toStdString(),metadata_sys_id(),metadata_comp_id());
    if (resolved["serialPortScan"].toBool()) result.insert("serialPortScan",true);
    if (resolved["serialBoardModel"].isString())
        result.insert("serialBoardModel", resolved["serialBoardModel"].toString());
    if (resolved["serialHeaderRoutes"].isObject()) {
        result.insert("serialHeaderRoutes", resolved["serialHeaderRoutes"].toObject().toVariantMap());
        result.insert("serialConfigured", resolved["serialConfigured"].toString());
        result.insert("serialResolved", resolved["serialResolved"].toString());
    }
    result.insert("hidden",resolved["hidden"].toBool());
    result.insert("label",resolved["label"].toString(param_id));
    result.insert("group",resolved["group"].toString());
    if(!resolved.isEmpty() && !resolved["writable"].toBool(true)) {
        result.insert("control","readonly"); result.insert("readOnly",true);
        result.insert("description",resolved["reason"].toString(resolved["description"].toString()));
        return result;
    }
    if (!documented.has_value()) {
        result.insert(QStringLiteral("control"), QStringLiteral("unsupported"));
        return result;
    }

    result.insert(QStringLiteral("description"),
                  QString::fromStdString(documented->description));
    result.insert(QStringLiteral("readOnly"), documented->is_read_only);
    result.insert(QStringLiteral("requiresReboot"), documented->requires_reboot);

    if (documented->is_read_only) {
        result.insert(QStringLiteral("control"), QStringLiteral("readonly"));
        return result;
    }

    if (documented->improved_int.has_value()) {
        const auto &setting = documented->improved_int.value();
        result.insert(QStringLiteral("minimum"), setting.min_value_int);
        result.insert(QStringLiteral("maximum"), setting.max_value_int);
        if (setting.has_enum_mapping()) {
            const auto keys = setting.int_enum_keys();
            const auto values = setting.int_enum_values();
            result.insert(QStringLiteral("keys"), keys);
            result.insert(QStringLiteral("values"), QVariant::fromValue(values));
            const bool binary = values.size() == 2 && values.contains(0) && values.contains(1);
            result.insert(QStringLiteral("control"), binary ? QStringLiteral("toggle")
                                                            : QStringLiteral("dropdown"));
        } else {
            const qint64 span = static_cast<qint64>(setting.max_value_int) -
                                static_cast<qint64>(setting.min_value_int);
            result.insert(QStringLiteral("control"), span >= 1 && span <= 256
                                                        ? QStringLiteral("slider")
                                                        : QStringLiteral("number"));
        }
        return result;
    }

    if (documented->improved_string.has_value()) {
        const auto &setting = documented->improved_string.value();
        const auto keys = setting.enum_keys();
        const auto values = setting.enum_values();
        if (!keys.isEmpty()) {
            result.insert(QStringLiteral("keys"), keys);
            result.insert(QStringLiteral("values"), values);
            result.insert(QStringLiteral("control"), QStringLiteral("dropdown"));
        } else {
            result.insert(QStringLiteral("control"), QStringLiteral("text"));
        }
        return result;
    }

    result.insert(QStringLiteral("control"), QStringLiteral("unsupported"));
    return result;
}

void MavlinkSettingsModel::finalize_update_param(QString param_id,std::variant<int32_t,std::string> value, bool success,bool log_result)
{
    if(success) refresh_metadata_async();
    set_last_updated_param_id(param_id);
    set_last_updated_param_success(success);
    if(log_result){
         std::stringstream ss;
         ss<<"Update "<<param_id.toStdString()<<" to ";
         if(std::holds_alternative<int32_t>(value)){
             ss<<std::get<int32_t>(value);
         }else{
             ss<<std::get<std::string>(value);
         }
         if(success){
             ss<<" success";
         }else{
             ss<<" failure";
         }
         QOpenHD::instance().show_toast(ss.str().c_str());
    }
    set_update_count(m_update_count+1);
    qDebug()<<"Update count:"<<m_update_count;
    emit parameterWriteFinished(param_id,success);
}

void MavlinkSettingsModel::perform_dirty_actions(const SettingData &data)
{
    // Extra hack
    if(data.unique_id=="FC_BATT_N_CELLS" && std::holds_alternative<int32_t>(data.value)){
        const auto int_value=std::get<int32_t>(data.value);
        if(int_value>0){
            QSettings settings;
            const auto settings_key="vehicle_battery_n_cells";
            const int vehicle_battery_n_cells=settings.value(settings_key,3).toInt();
            if(vehicle_battery_n_cells!=int_value){
                settings.setValue(settings_key,int_value);
                QOpenHD::instance().show_toast("Updated N Cells from air unit");
            }
        }
    }
}

void MavlinkSettingsModel::initializeSimulation(const QVariantMap& values) {
    m_simulation = true;
    beginResetModel();
    m_data.clear(); m_hidden_data.clear();
    for (auto it=values.begin(); it!=values.end(); ++it) {
        SettingData row{it.key(), int32_t(0)};
        if (it.value().userType()==QMetaType::QString) row.value=it.value().toString().toStdString();
        else row.value=int32_t(it.value().toInt());
        m_data.append(row);
    }
    endResetModel();
    set_has_params_fetched(true);
    set_update_count(m_update_count+1);
    set_settings_current(true);
}

bool MavlinkSettingsModel::setSimulationValue(const QString& id, const QVariant& value) {
    if (!m_simulation) return false;
    for (int i=0;i<m_data.size();++i) {
        if (m_data[i].unique_id!=id) continue;
        const auto meta=get_ui_metadata(id);
        if (meta.value("readOnly").toBool()) return false;
        if (std::holds_alternative<std::string>(m_data[i].value)) m_data[i].value=value.toString().toStdString();
        else {
            const int number=value.toInt();
            const auto enumValues=meta.value("values").value<QList<int>>();
            if(!enumValues.isEmpty() && !enumValues.contains(number))return false;
            if (meta.contains("minimum") && number<meta.value("minimum").toInt()) return false;
            if (meta.contains("maximum") && number>meta.value("maximum").toInt()) return false;
            m_data[i].value=int32_t(number);
        }
        emit dataChanged(index(i),index(i));
        set_last_updated_param_id(id); set_last_updated_param_success(true);
        set_update_count(m_update_count+1);
        return true;
    }
    return false;
}
