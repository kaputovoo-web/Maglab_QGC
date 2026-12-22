#pragma once

#include "UnitTest.h"

class ScalarBinaryParserTest : public UnitTest
{
    Q_OBJECT

private slots:
    void _decode();
    void _fragmentation();
    void _recovery();
    void _rejectInvalid();
    void _asciiCompatibility();
};
