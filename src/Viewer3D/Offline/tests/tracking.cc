// Standalone solver regression, no Qt, GPU, recorded data or aircraft required.
// From Offline: c++ -std=c++20 -O2 tests/tracking.cc ../../Maglab/Compensation/TRACK/McJre.cc -o /tmp/mcjre-test
#include <cmath>
#include <iostream>
#include <limits>

#include "../../../Maglab/Compensation/TRACK/McJre.h"

namespace {
// Generate the exact total field of a moving dipole independently from the
// first-order projection used by the estimator. Opposing passes are 20 s apart.
McJre::Pass observation(int id, double offset = 0)
{
    McJre::Pass pass{id, {-3000, 27000, -42000}, {}};
    for (int i = 0; i < 33; ++i) {
        const double t = 20. * id + (i - 16) / 3.;
        const double x = (i - 16) * (id % 2 ? 2 : -2);
        const double y = (id - 3) * 6.;
        const double dx = x - .12 * t, dz = 18;
        const double r2 = dx * dx + y * y + dz * dz;
        const double factor = -120000 / std::pow(r2, 1.5);
        const double field =
            std::hypot(pass.earth[0] + factor * 3 * dz * dx / r2, pass.earth[1] + factor * 3 * dz * y / r2,
                       pass.earth[2] + factor * (3 * dz * dz / r2 - 1));
        pass.samples[i] = {t, {x + offset, y, 10.}, field + 17 * id};
    }
    return pass;
}
}  // namespace

int main()
{
    McJre::Solution track;
    for (int id = 1; id <= 5; ++id) {
        track = McJre::solve(track, observation(id));
        if (track.estimates.empty() || track.estimates.back().pass.id != id || track.estimates.size() > 4)
            return 1;
        for (const double t : {0., 5., 15.}) {
            const auto& cov = track.horizontalCovariance;
            McJre::Vector plane{};
            for (int j = 0; j < 3; ++j)
                plane[j] = cov[0][j] + t * (cov[1][j] + t * cov[2][j]);
            const double det = plane[0] * plane[2] - plane[1] * plane[1];
            if (!(plane[0] > 0 && std::isfinite(det) && det > 0))
                return 7;
        }
    }
    const auto& last = track.estimates.back();
    const auto error = std::hypot(last.position[0] - .12 * last.time, last.position[1]);
    std::cout << "Horizontal error " << error << " m, east velocity " << last.velocity[0] << " m/s\n";
    if (!(error < 2 && std::abs(last.velocity[0] - .12) < .08 && track.fit > .9))
        return 2;
    if (!McJre::solve(track, observation(5)).estimates.empty())
        return 3;
    if (!McJre::solve(track, observation(6, 500)).estimates.empty())
        return 4;
    auto invalid = observation(6);
    invalid.samples[12].field = std::numeric_limits<double>::quiet_NaN();
    if (!McJre::solve(track, invalid).estimates.empty())
        return 5;
    for (auto& s : invalid.samples)
        s.field = 50000;
    if (!McJre::solve(track, invalid).estimates.empty())
        return 6;
    std::cout << "PASS: fixed lag, motion, baseline shifts, duplicates, wrong target, invalid and flat input\n";
}
