#pragma once

#include "ScalarFrameParser.h"

#include <QtCore/QByteArrayView>
#include <QtCore/QtEndian>

#include <cmath>

namespace ScalarBinaryParser {

// Fusion board v1.0. All offsets include the two sync bytes.
inline constexpr qsizetype frameSize = 109;
inline constexpr qsizetype crcOffset = 106;
enum class Result { Incomplete, Invalid, BadCrc, Valid };

inline quint16 crc16Xmodem(QByteArrayView bytes)
{
    quint16 crc = 0;
    for (const char byte : bytes) {
        crc ^= static_cast<quint16>(static_cast<quint8>(byte) << 8);
        for (int bit = 0; bit < 8; ++bit) {
            crc = static_cast<quint16>((crc << 1) ^ ((crc & 0x8000) ? 0x1021 : 0));
        }
    }
    return crc;
}

inline Result parse(QByteArrayView frame, ScalarFrameParser::Frame& out)
{
    if (frame.size() != frameSize) {
        return Result::Invalid;
    }
    const auto* p = reinterpret_cast<const uchar*>(frame.data());
    if (p[0] != 0xAA || p[1] != 0x55 || p[2] != frameSize || p[108] != 0xFF) {
        return Result::Invalid;
    }

    struct Block { int offset; quint8 id; quint8 count; };
    static constexpr Block blocks[] = {
        {3, 1, 5}, {22, 2, 1}, {26, 3, 5}, {48, 4, 3}, {56, 5, 1},
        {59, 6, 1}, {65, 7, 3}, {76, 8, 3}, {90, 9, 3},
    };
    for (const auto& block : blocks) {
        if (p[block.offset] != block.id || p[block.offset + 1] != block.count) {
            return Result::Invalid;
        }
    }
    const quint16 crc = qFromBigEndian<quint16>(p + crcOffset);
    if (crc16Xmodem(frame.first(crcOffset)) != crc) {
        return Result::BadCrc;
    }

    const auto i32 = [p](int offset) { return qFromLittleEndian<qint32>(p + offset); };
    ScalarFrameParser::Frame f;
    f.time = qFromLittleEndian<quint32>(p + 5) / 100.0;
    f.lat = i32(9) / 1e7;
    f.lon = i32(13) / 1e7;
    if (std::abs(f.lat) > 90.0 || std::abs(f.lon) > 180.0) {
        return Result::Invalid;
    }
    f.altitude = i32(17) / 100.0;
    f.fixType = p[21];
    f.lidar = qFromLittleEndian<quint16>(p + 24) / 100.0;
    f.op1 = i32(28) / 1e4;
    f.op2 = i32(32) / 1e4;
    // The offsets and int32 type give four bytes per axis despite the v1.0 length column.
    f.mx = i32(36) / 1e4;
    f.my = i32(40) / 1e4;
    f.mz = i32(44) / 1e4;
    f.roll = qFromLittleEndian<qint16>(p + 50) / 100.0;
    f.pitch = qFromLittleEndian<qint16>(p + 52) / 100.0;
    f.yaw = qFromLittleEndian<quint16>(p + 54) / 100.0;
    f.satellites = p[58];
    f.barometer = i32(61) / 100.0;
    f.column1 = i32(67) / 100.0; // Y
    f.column2 = i32(71) / 100.0; // X
    f.column3 = p[75];           // Zone
    f.gyroX = i32(78) / 1000.0;
    f.gyroY = i32(82) / 1000.0;
    f.gyroZ = i32(86) / 1000.0;
    f.accX = i32(92) / 1000.0;
    f.accY = i32(96) / 1000.0;
    f.accZ = i32(100) / 1000.0;
    f.count = qFromLittleEndian<quint16>(p + 104);
    f.crc = QString::number(crc, 16).rightJustified(4, QLatin1Char('0')).toUpper();
    out = f;
    return Result::Valid;
}

// Consume one candidate. Never split on a payload byte (including LF or FF).
// Advance just one byte on failure so a truncated packet cannot swallow the next frame.
inline Result take(QByteArray& buffer, ScalarFrameParser::Frame& out)
{
    const qsizetype start = buffer.indexOf("\xAA\x55");
    if (start < 0) {
        buffer.remove(0, buffer.size() - (buffer.endsWith('\xAA') ? 1 : 0));
        return Result::Incomplete;
    }
    buffer.remove(0, start);
    if (buffer.size() >= 3 && static_cast<quint8>(buffer.at(2)) != frameSize) {
        buffer.remove(0, 1);
        return Result::Invalid;
    }
    if (buffer.size() < frameSize) {
        return Result::Incomplete;
    }
    const auto result = parse(QByteArrayView(buffer).first(frameSize), out);
    buffer.remove(0, result == Result::Valid ? frameSize : 1);
    return result;
}

} // namespace ScalarBinaryParser
