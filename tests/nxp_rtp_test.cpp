#include "videostreaming/nxp/RtpAccessUnit.hpp"
#include <cassert>
#include <cstdio>
using Bytes=std::vector<uint8_t>;
static Bytes packet(uint16_t seq, uint32_t ts, bool marker, Bytes payload, uint32_t source=1) {
    Bytes p={0x80,uint8_t(96|(marker?128:0)),uint8_t(seq>>8),uint8_t(seq),
             uint8_t(ts>>24),uint8_t(ts>>16),uint8_t(ts>>8),uint8_t(ts),
             uint8_t(source>>24),uint8_t(source>>16),uint8_t(source>>8),uint8_t(source)};
    p.insert(p.end(),payload.begin(),payload.end()); return p;
}
int main() {
    {
        std::vector<Bytes> out;
        nxp::RtpAccessUnit r(false, [&](Bytes data, bool key) {
            assert(!key);
            out.push_back(std::move(data));
        }, true, true);
        auto send = [&](uint16_t seq, uint32_t ts, bool mark, Bytes payload) {
            auto p = packet(seq, ts, mark, std::move(payload));
            r.push(p.data(), p.size());
        };
        const Bytes refresh{6,6,2,0x13,0x10}, delta{0x41,0x80};
        const Bytes first{0x7c,0x81,0x80}, second{0x7c,0x81,0x40};
        const Bytes end{0x7c,0x41,0x11};
        send(1,1,false,refresh); send(2,1,false,delta); send(4,1,true,end);
        assert(out.empty()); // no partial acquisition
        send(5,2,false,refresh); send(6,2,true,delta);
        send(7,3,false,first); send(8,3,false,end); send(9,3,false,second);
        send(11,3,true,end);
        assert(out.size()==2 && r.partialPictures==1);
        assert(out.back()==Bytes({0,0,0,1,0x61,0x80,0x11}));
        send(12,4,false,first); send(14,4,true,end); // incomplete first slice
        assert(out.size()==2);
        send(15,5,false,delta); send(17,5,false,second); // no marker
        send(18,6,true,delta);
        assert(out.size()==3 && r.partialPictures==1);
    }
    {
        // Default live mode drops the damaged AU even during refresh.
        unsigned frames = 0;
        nxp::RtpAccessUnit r(false, [&](Bytes, bool) { ++frames; }, true);
        for (auto p : {packet(1,1,false,{6,6,2,0x13,0x10}),
                       packet(2,1,true,{0x41,0x80}),
                       packet(3,2,false,{0x41,0x80}),
                       packet(5,2,true,{0x7c,0x41,0x11}),
                       packet(6,3,true,{0x41,0x80})}) {
            r.push(p.data(), p.size());
        }
        assert(frames == 2 && r.partialPictures == 0);
    }
    {
        // x264 CBR + intra-refresh sends three standalone prefix SEIs.
        // Picture timing after the recovery point must not cancel entry.
        std::vector<std::optional<unsigned>> points;
        nxp::RtpAccessUnit r(false,[&](Bytes,bool key){
            assert(!key);
            points.push_back(r.recoveryFrames());
        },true);
        auto push=[&](uint16_t seq,uint32_t ts,bool mark,Bytes payload) {
            auto p=packet(seq,ts,mark,std::move(payload)); r.push(p.data(),p.size());
        };
        const Bytes timing={6,1,2,4,0x80,0x80}, delta={0x41,0x80};
        push(1,1,false,timing);
        push(2,1,true,delta);
        assert(points.empty());
        push(3,2,false,{6,0,4,0x91,0x93,0,3,0x80});
        push(4,2,false,{6,6,2,0x13,0x10,0x80});
        push(5,2,false,timing);
        push(6,2,false,delta);
        push(7,2,true,{0x41,0x40});
        assert(points.size()==1 && points.back()==8);
        push(9,3,false,timing); // gap before the next complete picture
        push(10,3,true,delta);
        assert(points.size()==2 && !points.back());
    }
    {
        // The Rockchip live path can join a sliced stream without seeing
        // any IDR. Verify the MPP 9-picture recovery SEI observed on Air.
        const Bytes recovery={6,6,2,0x13,0x10};
        const Bytes begin={0x7c,0x81,0x80}, end={0x7c,0x41,0x11};
        const Bytes delta={0x41,0x80};
        std::vector<std::optional<unsigned>> points;
        nxp::RtpAccessUnit r(false,[&](Bytes,bool key){
            assert(!key);
            points.push_back(r.recoveryFrames());
        },true);
        auto push=[&](uint16_t seq,uint32_t ts,bool mark,Bytes payload,uint32_t source=1) {
            auto p=packet(seq,ts,mark,std::move(payload),source); r.push(p.data(),p.size());
        };
        push(1,1,true,delta); assert(points.empty());
        push(2,2,false,recovery);
        push(3,2,false,begin);
        push(4,2,false,end);
        push(5,2,true,{0x41,0x40}); // second slice
        assert(points.size()==1 && points.back()==8);
        push(6,3,false,begin);
        push(8,4,true,delta); // lost end of previous picture
        assert(points.size()==2 && !points.back());
        push(9,5,false,begin);
        push(11,5,true,end); // incomplete slice
        push(13,6,true,{0x41,0x40}); // lost start of this picture
        assert(points.size()==2);
        push(14,7,true,delta);
        assert(points.size()==3);
        for(unsigned i=0;i<18;++i) push(15+i,8+i,true,delta);
        push(34,26,true,delta); // stale refresh indication
        assert(points.size()==21);
        push(35,27,false,recovery);
        push(36,27,true,delta);
        assert(points.size()==22 && points.back()==8);
        push(1,1,true,delta,2); // source change invalidates the old cadence
        assert(points.size()==22);
    }
    for (const Bytes& sei : std::vector<Bytes>{{6}, {6,6,3,0x13,0x10}, {6,6,1,0},
            {6,6,2,0x13,0x90}, {6,6,2,0x12,0x10}, {6,5,2,0x13,0x10}, {6,6,2,0x13,0x10,1}}) {
        nxp::RtpAccessUnit r(false,[](Bytes,bool){assert(false);},true);
        auto p=packet(1,1,false,sei);
        r.push(p.data(),p.size());
        p=packet(2,1,true,{0x41,0x80});
        r.push(p.data(),p.size());
    }
    {
        std::vector<bool> keys;
        nxp::RtpAccessUnit r(false,[&](Bytes,bool key){keys.push_back(key);});
        auto push=[&](uint16_t seq,uint32_t ts,bool mark,Bytes payload) {
            auto p=packet(seq,ts,mark,std::move(payload)); r.push(p.data(),p.size());
        };
        const Bytes key={0x65,0x80}, delta={0x41,0x80}, partial={0x7c,0x81,0x80};
        push(65533,1,true,key);
        push(65534,2,false,partial);
        push(0,3,true,key); // missing marker immediately before IDR, sequence wrap
        assert(keys.size()==2 && keys.back());
        push(1,4,false,partial);
        push(3,5,false,{24,0,2,0x67,1,0,2,0x68,1}); // aggregated SPS/PPS
        push(4,5,false,{0x7c,0x85,0x80});
        assert(keys.size()==2);
        push(5,5,true,{0x7c,0x45,0x44});
        assert(keys.size()==3 && keys.back());
        push(6,6,false,partial);
        push(8,7,true,delta); // predictive picture after a lost reference
        push(9,8,false,partial);
        push(11,9,false,{0x7c,0x85,0x40}); // second slice only
        push(12,9,true,{0x7c,0x45,0x44});
        push(13,10,false,partial);
        push(15,11,false,{0x7c,0x85,0x80});
        push(17,11,true,{0x7c,0x45,0x44}); // another gap within the IDR
        push(18,12,false,partial);
        push(20,13,true,{0x65}); // missing slice header
        push(22,14,true,key); // gap with no evidence of a lost tail
        assert(keys.size()==3);
        push(23,15,true,key);
        push(24,16,true,delta);
        assert(keys.size()==5 && !keys.back());
    }
    for(bool hevc: {false,true}) {
        std::vector<Bytes> out;
        nxp::RtpAccessUnit r(hevc,[&](Bytes bytes,bool){out.push_back(std::move(bytes));});
        auto send=[&](uint16_t seq,uint32_t ts,bool mark,Bytes bytes,uint32_t source=1) {
            auto p=packet(seq,ts,mark,std::move(bytes),source); r.push(p.data(),p.size());
        };
        Bytes key=hevc?Bytes{38,1,0x80,0x44}:Bytes{0x65,0x80,0x44};
        Bytes delta=hevc?Bytes{2,1,0x80,0x55}:Bytes{0x41,0x80,0x55};
        send(65534,1,true,delta); assert(out.empty());
        send(65535,2,true,key); assert(out.size()==1);
        send(0,3,true,delta); assert(out.size()==2); // sequence wrap
        send(0,3,true,delta); assert(out.size()==2); // duplicate
        send(2,4,true,delta); assert(out.size()==2); // missing packet
        send(3,5,true,delta); assert(out.size()==2); // no stale references
        send(4,6,true,key); assert(out.size()==3);
        // Reassemble fragmented keyframe, including multi-slice access unit.
        Bytes start=hevc?Bytes{98,1,uint8_t(128|19),0x80}:Bytes{0x7c,0x85,0x80};
        Bytes end=hevc?Bytes{98,1,uint8_t(64|19),0x44}:Bytes{0x7c,0x45,0x44};
        send(5,7,false,start); assert(out.size()==3);
        send(6,7,false,end); assert(out.size()==3);
        send(7,7,true,delta); assert(out.size()==4);
        // An unfinished FU at marker never reaches the VPU.
        send(8,8,true,start); assert(out.size()==4);
        send(9,9,true,delta); assert(out.size()==4);
        send(10,10,true,key); assert(out.size()==5);
        // Source restart can use a completely different sequence number.
        send(1,1,true,key,2); assert(out.size()==6);
        // Malformed aggregation and extension must not read beyond packet.
        send(2,2,true,hevc?Bytes{96,1,0xff,0xff,38}:Bytes{24,0xff,0xff,0x65},2);
        assert(out.size()==6);
        Bytes malformed={0x90,0xe0,0,3,0,0,0,3,0,0,0,2,0,0,0xff,0xff};
        r.push(malformed.data(),malformed.size()); assert(out.size()==6);
        // A new clean IDR always recovers after malformed input.
        send(3,3,true,key,2); assert(out.size()==7);
        // OpenHD reuses SSRC 0 across process restarts. A quiet stream must
        // reacquire even if the sequence number has moved backwards.
        auto restart=packet(0,0,true,key,2);
        r.push(restart.data(),restart.size(),nxp::RtpAccessUnit::Clock::now()+std::chrono::seconds(1));
        assert(out.size()==8);
    }
    puts("NXP RTP tests passed: H264/H265, loss, wrap, FU, multislice, restart, malformed input");
}
