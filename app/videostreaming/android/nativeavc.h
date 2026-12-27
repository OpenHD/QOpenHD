#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <mutex>
#include <memory>
#include <utility>
#include <thread>
#include <vector>
#include <poll.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

namespace phoneavc {
using Bytes = std::vector<uint8_t>;
using Clock = std::chrono::steady_clock;
struct Picture {
    Bytes data, sps, pps;
    Clock::time_point start;
    bool idr = false;
};

// Non-interleaved H.264 RTP. Only publish whole, marker-terminated pictures.
// Never let an incomplete FU or a missing slice contaminate the next IDR.
class Assembler {
    static constexpr size_t limit = 1024 * 1024;
    Picture pic;
    Bytes fragment, sps, pps, newSps, newPps;
    bool seen = false, damaged = false, closed = false, needIdr = true;
    uint32_t source = 0, timestamp = 0;
    uint16_t last = 0;
    Clock::time_point previous{};
    static uint32_t word(const uint8_t *p) {
        return uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3];
    }
    bool nal(const uint8_t *p, size_t n) {
        if (n < 2 || (p[0] & 128))
            return false;
        int type = p[0] & 31;
        if (type == 7 || type == 8) {
            if (n > 4096 || (type == 7 && n < 4))
                return false;
            auto &dst = type == 7 ? newSps : newPps;
            dst.assign({0, 0, 0, 1});
            dst.insert(dst.end(), p, p + n);
            return true;
        }
        if (type == 6 || type == 9 || type == 12)
            return true;
        if (type != 1 && type != 5)
            return false;
        if (pic.data.size() + 4 + n > limit || (!pic.data.empty() && pic.idr != (type == 5)))
            return false;
        pic.idr = type == 5;
        pic.data.insert(pic.data.end(), {0, 0, 0, 1});
        pic.data.insert(pic.data.end(), p, p + n);
        return true;
    }
    bool payload(const uint8_t *p, size_t n) {
        if (n < 2 || (p[0] & 128))
            return false;
        int type = p[0] & 31;
        if (type == 28) {
            if (n < 3 || (p[1] & 32) || (p[1] & 192) == 192)
                return false;
            const uint8_t header = (p[0] & 224) | (p[1] & 31);
            if (p[1] & 128) {
                if (!fragment.empty())
                    return false;
                fragment.push_back(header);
            }
            if (fragment.empty() || fragment.front() != header || fragment.size() + n - 2 > limit)
                return false;
            fragment.insert(fragment.end(), p + 2, p + n);
            if (!(p[1] & 64))
                return true;
            bool ok = nal(fragment.data(), fragment.size());
            fragment.clear();
            return ok;
        }
        if (!fragment.empty())
            return false;
        if (type != 24)
            return nal(p, n);
        ++p;
        --n;
        while (n >= 2) {
            size_t len = (size_t(p[0]) << 8) | p[1];
            p += 2;
            n -= 2;
            if (len > n || !nal(p, len))
                return false;
            p += len;
            n -= len;
        }
        return n == 0;
    }

  public:
    uint64_t gaps = 0, rejected = 0, waiting = 0, pictures = 0;
    void push(const uint8_t *p, size_t n, const std::function<void(Picture &)> &publish) {
        if (n < 13 || p[0] >> 6 != 2 || (p[1] & 127) != 96)
            return;
        const auto now = Clock::now();
        const auto src = word(p + 8), ts = word(p + 4);
        const uint16_t seq = uint16_t(p[2] << 8 | p[3]);
        const bool reset = !seen || src != source || now - previous > std::chrono::milliseconds(500);
        const uint16_t step = uint16_t(seq - last);
        if (!reset && (!step || step >= 32768))
            return;
        if (reset || ts != timestamp) {
            if (reset || !closed)
                needIdr = true;
            if (src != source) {
                sps.clear();
                pps.clear();
            }
            pic.data.clear();
            pic.idr = false;
            pic.start = now;
            newSps.clear();
            newPps.clear();
            fragment.clear();
            closed = damaged = false;
        }
        if (!reset && step != 1) {
            gaps += step - 1;
            damaged = needIdr = true;
        }
        seen = true;
        previous = now;
        source = src;
        timestamp = ts;
        last = seq;
        if (closed)
            return;
        size_t off = 12 + 4 * (p[0] & 15);
        if (p[0] & 16) {
            if (off + 4 > n)
                damaged = true;
            else
                off += 4 + 4 * (size_t(p[off + 2]) * 256 + p[off + 3]);
        }
        if (p[0] & 32) {
            const size_t pad = p[n - 1];
            if (!pad || pad >= n)
                damaged = true;
            else
                n -= pad;
        }
        if (!damaged && (off >= n || !payload(p + off, n - off)))
            damaged = true;
        if (!(p[1] & 128))
            return;
        closed = true;
        if (damaged || !fragment.empty()) {
            needIdr = true;
            ++rejected;
            return;
        }
        if (!newSps.empty() && newSps != sps) {
            sps = newSps;
            needIdr = true;
        }
        if (!newPps.empty() && newPps != pps) {
            pps = newPps;
            needIdr = true;
        }
        if (pic.data.empty())
            return;
        ++pictures;
        if ((needIdr && !pic.idr) || sps.empty() || pps.empty()) {
            ++waiting;
            return;
        }
        needIdr = false;
        pic.sps = sps;
        pic.pps = pps;
        publish(pic);
    }
};

// A two-picture mailbox with recycled storage. A broken dependency chain
// is resumed only at an IDR. The socket never waits on MediaCodec.
class Mailbox {
    std::array<Picture, 2> frames;
    unsigned head = 0, count = 0;
    bool sync = true, done = false;
    std::mutex lock;
    std::condition_variable ready;

  public:
    std::atomic<unsigned> dropped{0}, depth{0};
    void put(Picture &pic) {
        std::lock_guard<std::mutex> guard(lock);
        if (count == 2 || pic.idr) {
            dropped += count;
            count = 0;
            sync = true;
            depth = 0;
        }
        if (sync && !pic.idr) {
            ++dropped;
            return;
        }
        sync = false;
        std::swap(frames[(head + count) % 2], pic);
        depth = ++count;
        ready.notify_one();
    }
    bool take(Picture &pic) {
        std::unique_lock<std::mutex> guard(lock);
        ready.wait(guard, [this] { return done || count; });
        if (done)
            return false;
        std::swap(pic, frames[head]);
        head ^= 1;
        depth = --count;
        return true;
    }
    void recover() {
        std::lock_guard<std::mutex> guard(lock);
        if (count && frames[head].idr)
            return;
        dropped += count;
        count = 0;
        depth = 0;
        sync = true;
    }
    void close() {
        std::lock_guard<std::mutex> guard(lock);
        done = true;
        ready.notify_all();
    }
};

class Receiver {
    Mailbox queue;
    std::atomic<bool> running{false};
    int fd = -1;
    std::thread input, decode;

  public:
    std::atomic<unsigned> stalls{0}, stale{0}, accepted{0}, ageMs{0};
    std::atomic<uint64_t> gaps{0}, rejected{0}, waiting{0}, pictures{0};
    bool start(int port, std::function<bool(const Picture &)> submit) {
        if (fd != -1 || port < 1 || port > 65535)
            return false;
        fd = socket(AF_INET, SOCK_DGRAM, 0);
        if (fd < 0)
            return false;
        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_port = htons(port);
        if (bind(fd, reinterpret_cast<sockaddr *>(&addr), sizeof addr) != 0) {
            ::close(fd);
            fd = -1;
            return false;
        }
        running = true;
        decode = std::thread([this, submit] {
            Picture pic;
            while (queue.take(pic)) {
                const auto age =
                    std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - pic.start);
                ageMs = unsigned(age.count());
                if (age.count() > 80) {
                    ++stale;
                    queue.recover();
                } else if (!submit(pic)) {
                    ++stalls;
                    queue.recover();
                } else
                    ++accepted;
            }
        });
        input = std::thread([this] {
            Assembler parser;
            std::array<uint8_t, 65536> buffer;
            pollfd fds{fd, POLLIN, 0};
            const std::function<void(Picture &)> publish = [this](Picture &pic) { queue.put(pic); };
            while (running) {
                if (poll(&fds, 1, 25) <= 0)
                    continue;
                auto n = recv(fd, buffer.data(), buffer.size(), MSG_DONTWAIT);
                if (n <= 0)
                    continue;
                parser.push(buffer.data(), size_t(n), publish);
                gaps = parser.gaps;
                rejected = parser.rejected;
                waiting = parser.waiting;
                pictures = parser.pictures;
            }
        });
        return true;
    }
    unsigned depth() const { return queue.depth.load(); }
    unsigned drops() const { return queue.dropped.load() + stale.load() + stalls.load(); }
    ~Receiver() {
        running = false;
        queue.close();
        if (input.joinable())
            input.join();
        if (decode.joinable())
            decode.join();
        if (fd >= 0)
            ::close(fd);
    }
};
} // namespace phoneavc
