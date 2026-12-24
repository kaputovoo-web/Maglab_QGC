target_sources(${CMAKE_PROJECT_NAME} PRIVATE ScalarBinaryParserTest.cc ScalarBinaryParserTest.h)
add_qgc_test(ScalarBinaryParserTest LABELS Unit Utilities)

target_sources(${CMAKE_PROJECT_NAME} PRIVATE SurveyNamingTest.cc SurveyNamingTest.h)
add_qgc_test(SurveyNamingTest LABELS Unit Utilities)

target_sources(${CMAKE_PROJECT_NAME} PRIVATE YoloDetectionTest.cc YoloDetectionTest.h)
add_qgc_test(YoloDetectionTest LABELS Unit Utilities)
