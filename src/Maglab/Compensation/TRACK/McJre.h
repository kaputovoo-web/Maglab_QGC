#pragma once

#include <array>
#include <vector>

// Local ENU metres (z = AMSL), seconds and nT. Each pass is one 1-D OBF window.
namespace McJre {
using Vector = std::array<double, 3>;

struct Sample
{
    double time;
    Vector sensor;
    double field;
};

struct Pass
{
    int id;
    Vector earth;
    std::array<Sample, 33> samples;
};

struct Estimate
{
    Pass pass;
    double time;
    Vector position;
    Vector velocity;
    Vector positionStd;
    Vector velocityStd;
};

struct Solution
{
    std::vector<Estimate> estimates;
    Vector moment;
    double fit = 0;
    // Newest pass. Rows are constant, linear and quadratic coefficients in
    // seconds for Cov(position + t * velocity), packed as (EE, EN, NN).
    std::array<Vector, 3> horizontalCovariance{};
};

// Empty solution means that the pass failed association or fit validation.
// Revisions of the same peak are solved against the same immutable prior.
Solution solve(const Solution& prior, const Pass& pass);
}  // namespace McJre
