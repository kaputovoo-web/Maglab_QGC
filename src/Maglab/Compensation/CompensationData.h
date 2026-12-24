#pragma once

#include <QStringList>
#include <cmath>

namespace CompensationData {

// Both recorders can omit trailing fields. Never shift the appended result
// into the CRC column, or accept a damaged binary fragment as another column.
inline QStringList readRow(const QString& line, qsizetype width)
{
    if (line.contains(QChar::Null) || line.contains(QChar::ReplacementCharacter)) return {};
    auto fields = line.split(QLatin1Char(','));
    while (fields.size() > width && fields.last().trimmed().isEmpty()) fields.removeLast();
    if (fields.size() > width) return {};
    while (fields.size() < width) fields.append(QString());
    return fields;
}

inline bool number(const QString& field, double& value)
{
    bool ok = false;
    value = field.trimmed().toDouble(&ok);
    return ok && std::isfinite(value);
}

} // namespace CompensationData
