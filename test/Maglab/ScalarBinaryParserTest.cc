#include "ScalarBinaryParserTest.h"

#include "ScalarBinaryParser.h"

using ScalarBinaryParser::Result;
using ScalarFrameParser::Frame;

namespace {

// Independently encoded with Python struct.pack and binascii.crc_hqx(payload, 0).
const QByteArray packet = QByteArray::fromHex(
        "aa556d0105b48233010864511546167f472efbffff0602016eb20305d269cd1dee2f811deb"
        "32a4f8e00c5301b06c03fe04032efb29099f8c0501110601f8f6ffff070334f5e9014ee593"
        "181408039cffffffc8000000d4feffff09030a000000ecffffff52260000ffff8edfff");

} // namespace

void ScalarBinaryParserTest::_decode()
{
    QCOMPARE(ScalarBinaryParser::crc16Xmodem("123456789"), 0x31C3);
    Frame f;
    QCOMPARE(ScalarBinaryParser::parse(packet, f), Result::Valid);
    QCOMPARE(f.time, 201530.12);
    QCOMPARE(f.lat, 35.765556);
    QCOMPARE(f.lon, 119.951111);
    QCOMPARE(f.altitude, -12.34);
    QCOMPARE(f.fixType, 6);
    QCOMPARE(f.lidar, 456.78);
    QCOMPARE(f.op1, 50000.1234);
    QCOMPARE(f.op2, 49500.5678);
    QCOMPARE(f.mx, -12345.6789);
    QCOMPARE(f.my, 2222.0);
    QCOMPARE(f.mz, -3333.0);
    QCOMPARE(f.roll, -12.34);
    QCOMPARE(f.pitch, 23.45);
    QCOMPARE(f.yaw, 359.99);
    QCOMPARE(f.satellites, 17.0);
    QCOMPARE(f.barometer, -23.12);
    QCOMPARE(f.column1, 321098.76);
    QCOMPARE(f.column2, 4123456.78);
    QCOMPARE(f.column3, 20.0);
    QCOMPARE(f.gyroX, -0.1);
    QCOMPARE(f.gyroY, 0.2);
    QCOMPARE(f.gyroZ, -0.3);
    QCOMPARE(f.accX, 0.01);
    QCOMPARE(f.accY, -0.02);
    QCOMPARE(f.accZ, 9.81);
    QCOMPARE(f.count, 65535U);
    QCOMPARE(f.crc, QStringLiteral("8EDF"));
}

void ScalarBinaryParserTest::_fragmentation()
{
    Frame f;
    for (qsizetype split = 1; split < packet.size(); ++split) {
        QByteArray buffer = "noise" + packet.left(split);
        QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::Incomplete);
        buffer += packet.mid(split) + packet.left(104) + QByteArray::fromHex("000093d0ff");
        QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::Valid);
        QCOMPARE(f.count, 65535U);
        QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::Valid);
        QCOMPARE(f.count, 0U);
        QVERIFY(buffer.isEmpty());
    }
}

void ScalarBinaryParserTest::_recovery()
{
    Frame f;
    QByteArray bad = packet;
    bad[28] ^= 1;
    QByteArray buffer = QByteArray::fromHex("aa5500") + bad + packet.left(57) + packet;
    QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::Invalid);
    QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::BadCrc);
    QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::Invalid);
    QCOMPARE(ScalarBinaryParser::take(buffer, f), Result::Valid);
    QCOMPARE(f.op1, 50000.1234);
    QVERIFY(buffer.isEmpty());
}

void ScalarBinaryParserTest::_rejectInvalid()
{
    Frame f;
    f.count = 123;
    for (qsizetype i = 0; i < packet.size(); ++i) {
        QByteArray bad = packet;
        bad[i] ^= 1;
        QVERIFY(ScalarBinaryParser::parse(bad, f) != Result::Valid);
        QCOMPARE(f.count, 123U);
    }
    // CRC-correct frames with a wrong block ID, wrong field count or invalid coordinates.
    for (int i : {26, 27, 12, 16}) {
        QByteArray bad = packet;
        bad[i] = 0x7f;
        const auto crc = ScalarBinaryParser::crc16Xmodem(QByteArrayView(bad).first(106));
        qToBigEndian(crc, bad.data() + 106);
        QCOMPARE(ScalarBinaryParser::parse(bad, f), Result::Invalid);
    }
}

void ScalarBinaryParserTest::_asciiCompatibility()
{
    Frame f;
    const QByteArray prefix("UU+1+121212.00+120+35+18+3+2+50000+49500+1+2+3+4+5+6+10+1+");
    QVERIFY(ScalarFrameParser::parse(prefix + "1+2+3+4+5+6", f));
    QCOMPARE(f.gyroX, 1.0);
    QVERIFY(ScalarFrameParser::parse(prefix + "7+8+9+1+2+3+4+5+6+42+ABCD", f));
    QCOMPARE(f.column3, 9.0);
    QCOMPARE(f.accZ, 6.0);
    QCOMPARE(f.count, 42U);
    QVERIFY(!ScalarFrameParser::parse(packet, f));
}

UT_REGISTER_TEST(ScalarBinaryParserTest, TestLabel::Unit, TestLabel::Utilities)
