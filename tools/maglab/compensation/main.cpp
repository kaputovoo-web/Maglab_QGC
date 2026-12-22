#include "AMC/AMCCompensationController.h"
#include "ITLACNN/ITLACNNCompensationController.h"

#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QTextStream>
#include <cmath>

static int fail(const QString &message)
{
    QTextStream(stderr) << message << Qt::endl;
    return 1;
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QCommandLineParser parser;
    parser.setApplicationDescription("Offline compensation of recorded MagLab survey CSV files.");
    parser.addHelpOption();
    parser.addPositionalArgument("mode", "scalar (AMC) or vector (ITL-ACNN)");
    parser.addPositionalArgument("training.csv", "Calibration survey");
    parser.addPositionalArgument("target.csv", "Survey to compensate");
    parser.addOption({"rate", "Input sample rate in Hz", "Hz", "20"});
    parser.addOption({"cutoff", "Low-pass cutoff in Hz", "Hz", "1"});
    parser.addOption({"pump", "Scalar optical pump (1 or 2)", "number", "1"});
    parser.addOption({"epochs", "Vector training epochs (1 to 1000)", "count", "50"});
    parser.process(app);
    const auto args = parser.positionalArguments();
    if (args.size() != 3 || (args[0] != "scalar" && args[0] != "vector")) {
        parser.showHelp(1);
    }
    const bool scalar = args[0] == "scalar";
    const double rate = parser.value("rate").toDouble();
    const double cutoff = parser.value("cutoff").toDouble();
    const int pump = parser.value("pump").toInt();
    const int epochs = parser.value("epochs").toInt();
    if (!std::isfinite(rate) || !std::isfinite(cutoff) || rate < 1 || rate > 200 ||
        cutoff < 0.01 || cutoff > 20 || cutoff >= rate / 2) {
        return fail("Require 1–200 Hz sampling and 0.01–20 Hz cutoff below half the sampling rate.");
    }
    if ((scalar && parser.isSet("epochs")) || (!scalar && parser.isSet("pump")) ||
        pump < 1 || pump > 2 || epochs < 1 || epochs > 1000) {
        return fail("Use --pump 1|2 with scalar or --epochs 1–1000 with vector.");
    }
    const QFileInfo training(args[1]), target(args[2]);
    if (!training.isFile() || !target.isFile()) {
        return fail("Provide existing training and target CSV files.");
    }
    const QString suffix = scalar ? "_AMC.csv" : "_ITLACNN.csv";
    const QString out = target.dir().filePath(target.completeBaseName() + suffix);
    if (QFileInfo::exists(out) || QFileInfo(out).isSymLink()) {
        return fail("Output already exists: " + out);
    }
    if (training.canonicalFilePath() == target.canonicalFilePath()) {
        QTextStream(stderr) << "Training and target are identical. This is an in-sample check only." << Qt::endl;
    }
    auto run = [&](auto &controller) {
        controller.setTrainingPath(training.absoluteFilePath());
        controller.setTargetPath(target.absoluteFilePath());
        controller.setSampleRate(rate);
        controller.setCutoff(cutoff);
        controller.run();
        if (!controller.errorString().isEmpty()) {
            return fail(controller.errorString());
        }
        if (controller.outputPath().isEmpty()) {
            return fail("No output produced.");
        }
        QTextStream(stdout) << controller.outputPath() << Qt::endl
                            << QJsonDocument::fromVariant(controller.metrics()).toJson(QJsonDocument::Compact) << Qt::endl;
        return 0;
    };
    if (scalar) {
        AMCCompensationController controller;
        controller.setPumpIndex(pump - 1);
        return run(controller);
    }
    ITLACNNCompensationController controller;
    controller.setEpochs(epochs);
    return run(controller);
}
