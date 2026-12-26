import QtQuick 2.12
import QtTest 1.2
import "../qml/ui/widgets/LinkQuality.js" as Quality

TestCase {
    name: "LinkQuality"
    function score(mcs, width, rssi, snr, loss, fec, blocks) {
        return Quality.estimate(mcs, width, rssi, snr, loss, fec, blocks, 0.6, 0.3, 0.1, 0)
    }
    function test_artlink() {
        compare(Quality.artLink(true, 8, 40, 0), 100)
        verify(Quality.artLink(true, 6, 20, 0) >= 63)
        verify(Quality.artLink(true, 5, 10, 0) < 63)
        verify(Quality.artLink(true, 3, 5, 0) < 38)
        compare(Quality.artLink(true, 10, 40, 5), 25)
        compare(Quality.artLink(false, 10, 40, 0), -1)
        compare(Quality.artLink(true, -1, 40, 0), -1)
        compare(Quality.artLink(true, 6, 0, 0), -1)
    }
    function test_margin() {
        var levels = {}
        var previous = 100
        for (var db = 30; db >= -10; db--) {
            var current = score(2, 20, -77 + db, 10 + db, Math.max(0, 10-db), 20, 0)
            verify(current <= previous)
            previous = current
            levels[Math.round(current * 8 / 100)] = true
        }
        verify(Object.keys(levels).length >= 7)
        verify(score(5, 40, -70, 18, 0, 20, 0) < score(2, 20, -70, 18, 0, 20, 0))
        verify(score(2, 40, -70, -128, 0, 20, 0) < score(2, 20, -70, -128, 0, 20, 0))
    }
    function test_loss() {
        var last = 101
        for (var i = 0; i <= 100; ++i) {
            var value = score(2, 20, -51, 35, i, 20, 0)
            verify(value <= last)
            last = value
        }
        compare(last, 0)
        verify(score(2,20,-55,35,5,20,0) > score(2,20,-55,35,6,20,0))
        verify(score(2,20,-55,35,5,40,0) > score(2,20,-55,35,5,10,0))
        verify(score(2,20,-55,35,1,20,5) < 30)
        compare(Quality.blockPercent({total:120, lost:6}, 20, 2), -1)
        compare(Quality.blockPercent({total:20, lost:1}, 120, 4), 3)
    }
    function test_missing() {
        compare(score(-1,-1,-128,-128,-1,-1,-1), -1)
        compare(score(2,20,-128,30,-1,-1,-1), 100)
        compare(score(2,20,-57,-128,-1,-1,-1), 100)
    }
}
