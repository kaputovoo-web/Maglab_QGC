#pragma once

#include <QSet>
#include <QDate>
#include <QDir>
#include <QRegularExpression>

namespace SurveyTaskFolder {

// Only the survey folder carries the mutable name. Other assets keep the
// original date-time session key, including the collision counter.
inline QString key(const QString& folder)
{
    static const QRegularExpression pattern(QStringLiteral(R"(^(\d{6}-(?:RUNNING|\d{6})(?:_\d+)?)(?:-.+)?$)"));
    return pattern.match(folder).captured(1);
}

inline QString create(const QDir& day, const QString& task, const QString& stem)
{
    const QString date = day.dirName();
    const QString clock = task.mid(11);
    const bool compact = QDate::fromString(date, Qt::ISODate).isValid()
        && task.startsWith(date + '-') && !clock.isEmpty() && key(clock) == clock;
    const QStringList siblings = day.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    QSet<QString> taken;
    for (const auto& sibling : siblings) {
        taken.insert(sibling);
        if (compact) taken.insert(key(sibling));
    }
    for (int i = 1; i <= siblings.size() + 1; ++i) {
        const QString suffix = i == 1 ? QString() : "_" + QString::number(i);
        const QString id = (compact ? clock : task) + suffix;
        if (taken.contains(task + suffix) || taken.contains(id)) continue;
        const QString folder = compact && !stem.isEmpty() ? id + "-" + stem : id;
        // mkdir is exclusive. Never append to an existing recording on a race.
        return day.mkdir(folder) ? day.filePath(folder) : QString();
    }
    return {};
}

} // namespace SurveyTaskFolder
