#include "YoloDetectionTest.h"

#include "Photo/YoloDetectionController.h"

#include <QImage>
#include <QSignalSpy>
#include <QTemporaryDir>

#ifdef MAGLAB_HAS_LIBTORCH
#ifdef slots
#undef slots
#endif
#include <torch/script.h>
#endif

void YoloDetectionTest::_filterAndInvalidate()
{
#ifndef MAGLAB_HAS_LIBTORCH
    QSKIP("YOLO requires LibTorch");
#else
    // Use a deterministic detector with two overlapping boxes. No downloads or survey data.
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const QString modelPath = dir.filePath("scores.torchscript");
    torch::jit::script::Module module("fixture");
    module.register_buffer("boxes", torch::tensor({
        {300.f, 301.f, 100.f, 200.f, 400.f},
        {300.f, 301.f, 100.f, 200.f, 400.f},
        {20.f, 20.f, 20.f, 20.f, 20.f},
        {20.f, 20.f, 20.f, 20.f, 20.f},
        {.94f, .96f, .75f, .45f, .10f}
    }).unsqueeze(0));
    module.define("def forward(self, x: Tensor) -> Tensor:\n    return self.boxes\n");
    module.save(modelPath.toStdString());
    QImage image(640, 640, QImage::Format_RGB888);
    image.fill(Qt::white);
    const QString imagePath = dir.filePath("input.png");
    QVERIFY(image.save(imagePath));

    YoloDetectionController detector;
    QSignalSpy done(&detector, &YoloDetectionController::finished);
    detector.setImagePath(imagePath);
    detector.setModelPath(modelPath);
    detector.run();
    QTRY_COMPARE(done.size(), 1);
    QVERIFY2(done.last().first().toBool(), qPrintable(detector.errorString()));
    QCOMPARE(detector.detections().size(), 2);
    detector.setConfidence(.99);
    QVERIFY(detector.detections().isEmpty());
    detector.setConfidence(.01);
    QCOMPARE(detector.detections().size(), 4);
    detector.setDisplayLimit(1);
    QCOMPARE(detector.detections().size(), 1);
    QCOMPARE(detector.detections().first().toMap().value("confidence").toFloat(), .96f);
    detector.setDisplayLimit(2);
    QCOMPARE(detector.detections().size(), 2);
    QCOMPARE(detector.detections().last().toMap().value("confidence").toFloat(), .75f);
    detector.setConfidence(.8);
    QCOMPARE(detector.detections().size(), 1);
    detector.setDisplayLimit(0);
    detector.setConfidence(.01);
    QCOMPARE(detector.detections().size(), 4);
    QCOMPARE(done.size(), 1);

    detector.run();
    detector.clear();
    QTRY_COMPARE(done.size(), 2);
    QVERIFY(!done.last().first().toBool());
    detector.setConfidence(.5);
    QVERIFY(detector.detections().isEmpty());
#endif
}

UT_REGISTER_TEST(YoloDetectionTest, TestLabel::Unit, TestLabel::Utilities)
