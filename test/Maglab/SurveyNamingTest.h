#pragma once

#include "UnitTest.h"

class SurveyNamingTest : public UnitTest
{
    Q_OBJECT
private slots:
    void _recordAndRename();
    void _legacyAndCompensation();
    void _rejectUnsafeNames();
    void _numberedTasks();
    void _simulationIsolation();
    void _asyncFilesAndHistory();
    void _storagePages();
    void _trashSingleFile();
    void _recoverTrash();
    void _purgeSnapshot();
    void _compensationRows();
    void _previewPeaks();
    void _compensationTrackTurns();
    void _comparisonPeaks();
};
