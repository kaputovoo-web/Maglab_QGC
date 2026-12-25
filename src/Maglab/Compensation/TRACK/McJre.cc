#include "McJre.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <numeric>
#include <random>

// Online version of MC-JRE.m. Keep a fixed lag and update only the changed
// segment's normal equations on a Metropolis step. No scene/target truth input.
namespace McJre {
namespace {
constexpr int lag = 4;
constexpr double maxSpeed = 1.5;  // component bound, m/s
constexpr double invalid = std::numeric_limits<double>::infinity();
using V = Vector;

V operator+(V a, const V& b)
{
    for (int j = 0; j < 3; ++j)
        a[j] += b[j];
    return a;
}

V operator-(V a, const V& b)
{
    for (int j = 0; j < 3; ++j)
        a[j] -= b[j];
    return a;
}

V operator*(V a, double b)
{
    for (double& x : a)
        x *= b;
    return a;
}

double dot(const V& a, const V& b)
{
    return std::inner_product(a.begin(), a.end(), b.begin(), 0.0);
}

double sq(double x)
{
    return x * x;
}

double norm(const V& v)
{
    return std::sqrt(dot(v, v));
}

double horizontal(const V& v)
{
    return std::hypot(v[0], v[1]);
}

bool finite(const V& v)
{
    return std::all_of(v.begin(), v.end(), [](double x) { return std::isfinite(x); });
}

struct Segment
{
    Pass data;
    V centre{};
    double time = 0;
    double scale = 0;
    double noise = 0;
    double energy = 0;
    double mmi = 0;

    bool prepare()
    {
        auto& s = data.samples;
        if (!finite(data.earth) || norm(data.earth) < 1e-6)
            return false;
        data.earth = data.earth * (1 / norm(data.earth));
        double mean = 0, curvature = 0;
        for (size_t i = 0; i < s.size(); ++i) {
            const auto& p = s[i];
            if (!finite(p.sensor) || !std::isfinite(p.time) || !std::isfinite(p.field) || std::abs(p.field) > 1e7 ||
                std::abs(p.time) > 1e11 || norm(p.sensor) > 1e7 ||
                (i && (p.time < s[i - 1].time || p.time - s[i - 1].time > 10)))
                return false;
            mean += p.field;
            if (i >= 2)
                curvature += sq(p.field - 2 * s[i - 1].field + s[i - 2].field);
        }
        if (s.back().time - s.front().time < .1)
            return false;
        scale = horizontal(s.back().sensor - s.front().sensor) / 4;
        if (scale < 2 || scale > 41)
            return false;
        mean /= s.size();
        double peak = -1, low = 0, high = 0;
        for (size_t i = 0; i < s.size(); ++i) {
            auto& p = s[i];
            p.field -= mean;
            energy += sq(p.field);
            low = std::min(low, p.field);
            high = std::max(high, p.field);
            // Keep the time origin inside the pass. A large DC offset after
            // centring a one-sided lobe can otherwise put it on the turn.
            if (i >= 6 && i + 6 < s.size() && std::abs(p.field) > peak) {
                centre = p.sensor;
                time = p.time;
                peak = std::abs(p.field);
            }
        }
        if (energy < 1e-5)
            return false;
        // Floor the noise for clean simulated data. Adjacent interpolated samples
        // are correlated, so do not give a noiseless pass infinite weight.
        const double rms = std::sqrt(energy / s.size());
        noise = std::max(.1, std::clamp(std::sqrt(curvature / (6 * (s.size() - 2))), .055 * rms, .4 * rms));
        mmi = (high - low) * std::pow(std::max({1., centre[2], scale}), 3) / 200.;
        return true;
    }
};

struct State
{
    V p{}, v{};
};

struct Normal
{
    V c[3]{}, b{};
    double q = 0;

    void add(const Normal& a)
    {
        for (int j = 0; j < 3; ++j)
            c[j] = c[j] + a.c[j];
        b = b + a.b;
        q += a.q;
    }

    // Small Cholesky solve with trace-relative damping for near-collinear data.
    V moment() const
    {
        const double ridge = 1e-9 * (c[0][0] + c[1][1] + c[2][2]) + 1e-28;
        const double a = std::sqrt(c[0][0] + ridge), d = c[1][0] / a, e = c[2][0] / a;
        const double f = std::sqrt(c[1][1] + ridge - d * d), g = (c[2][1] - e * d) / f;
        const double h = c[2][2] + ridge - e * e - g * g;
        if (!(h > 0))
            return {};
        const double x = b[0] / a, y = (b[1] - d * x) / f;
        const double mz = (b[2] - e * x - g * y) / h, my = (y - g * mz) / f;
        return {(x - d * my - e * mz) / a, my, mz};
    }

    double residual(const V& m) const
    {
        return std::max(0., q - 2 * dot(b, m) + dot(m, {dot(c[0], m), dot(c[1], m), dot(c[2], m)}));
    }
};

struct Block
{
    State state;
    Normal stats;
    V direction{};

    bool compute(const Segment& seg, const State& next)
    {
        for (double x : next.v)
            if (std::abs(x) > maxSpeed)
                return false;
        if (next.p[2] > .5 || next.p[2] < -3 * seg.scale || horizontal(next.p - seg.centre) > 2.5 * seg.scale)
            return false;
        state = next;
        stats = {};
        V sum{};
        for (const auto& sample : seg.data.samples) {
            const auto r = sample.sensor - next.p - next.v * (sample.time - seg.time);
            const double rr = dot(r, r);
            if (rr < .25)
                return false;
            const V row =
                (r * (3 * dot(seg.data.earth, r) / rr) - seg.data.earth) * (100 / (rr * std::sqrt(rr) * seg.noise));
            sum = sum + row;
            stats.b = stats.b + row * (sample.field / seg.noise);
            for (int j = 0; j < 3; ++j)
                stats.c[j] = stats.c[j] + row * row[j];
        }
        // Project out an independent DC baseline on each pass, as in MC-JRE.
        for (int j = 0; j < 3; ++j)
            stats.c[j] = stats.c[j] - sum * (sum[j] / seg.data.samples.size());
        stats.q = seg.energy / sq(seg.noise);
        const V m = stats.moment();
        if (!finite(m) || norm(m) < 1e-6)
            return false;
        direction = m * (1 / norm(m));
        return true;
    }
};

using Chain = std::array<Block, lag>;

struct Posterior
{
    std::array<Segment, lag> segments{};
    int n = 0;
    double mmi = 0;
    const Estimate* history = nullptr;

    double cost(const Chain& chain, V* output = nullptr) const
    {
        Normal joint;
        for (int k = 0; k < n; ++k)
            joint.add(chain[k].stats);
        const auto m = joint.moment();
        const double strength = norm(m);
        if (!(strength > 1e-6) || !finite(m))
            return invalid;
        if (output)
            *output = m;
        // Keep the data-derived MMI term. The paper experiment's fixed 500 A m²
        // prior is not known for an arbitrary field survey.
        double loss = .5 * (joint.residual(m) + sq(std::log(strength / mmi) / .5));
        for (int k = 0; k < n; ++k) {
            const State& s = chain[k].state;
            loss += (1 - dot(chain[k].direction, m) / strength) / sq(.15);
            // A soft surface prior allows submerged survey anomalies.
            loss += .5 * sq(s.p[2] / std::max(1., .6 * segments[k].scale));
            // Do not lock the first cross-track ambiguity into the second pass.
            if (k < n - 1 && n == lag) {
                const auto& old = history[k];
                for (int j = 0; j < 3; ++j) {
                    loss +=
                        .5 * sq((s.p[j] - old.position[j]) / std::max(.25 * segments[k].scale, 3 * old.positionStd[j]));
                    loss += .5 * sq((s.v[j] - old.velocity[j]) / std::max(.2, 3 * old.velocityStd[j]));
                }
            }
            if (k) {
                const auto& prev = chain[k - 1].state;
                const double dt = segments[k].time - segments[k - 1].time;
                const auto dr = s.p - prev.p - (s.v + prev.v) * (.5 * dt);
                const auto dv = s.v - prev.v;
                loss += .5 * dot(dr, dr) / sq(std::clamp(std::hypot(.5, .03 * dt), .8, 6.));
                loss += .5 * dot(dv, dv) / sq(std::min(.08 * dt, .2));
            } else {
                loss += .5 * dot(s.v, s.v) / sq(.35);
            }
        }
        return loss;
    }
};

// Seed a new pass on a coarse volume around the observed peak, then refine
// locally. For revisits also test the constant-velocity extrapolation.
bool seed(const Posterior& model, Chain& best)
{
    const int k = model.n - 1;
    const auto& seg = model.segments[k];
    const State prev = k ? best[k - 1].state : State{};
    const double dt = k ? seg.time - model.segments[k - 1].time : 1.;
    double minimum = invalid;
    Chain candidate = best;
    auto attempt = [&](State s) {
        if (!candidate[k].compute(seg, s))
            return;
        const double loss = model.cost(candidate);
        if (loss < minimum) {
            best = candidate;
            minimum = loss;
        }
    };
    if (k)
        attempt({prev.p + prev.v * dt, prev.v});
    for (int ix = -5; ix <= 5; ++ix)
        for (int iy = -5; iy <= 5; ++iy)
            for (int iz = 0; iz <= 5; ++iz) {
                const V p = {seg.centre[0] + ix * .25 * seg.scale, seg.centre[1] + iy * .25 * seg.scale,
                             -iz * .3 * seg.scale};
                attempt({p, prev.v});
                if (k)
                    attempt({p, (p - prev.p) * (1 / dt)});
            }
    if (!std::isfinite(minimum))
        return false;
    for (double step = .125 * seg.scale; step > .025; step *= .5) {
        for (int j = 0; j < 3; ++j)
            for (double sign : {-1., 1.}) {
                State trial = best[k].state;
                trial.p[j] += step * sign;
                attempt(trial);
            }
    }
    return true;
}

// The first pass alone cannot resolve cross-track range and moment uniquely.
// Re-fit all peak times with a common velocity before allowing per-pass motion.
// Bounded multistart search replaces the MATLAB lsqnonlin recovery step.
void recover(const Posterior& model, Chain& best)
{
    if (model.n < 2)
        return;
    const auto& segments = model.segments;
    const int last = model.n - 1;
    const double span = segments[last].time - segments[0].time;
    const double mid = (segments[last].time + segments[0].time) * .5;
    const double scale = segments[last].scale;
    double optimum = model.cost(best);
    const V centre = (segments[last].centre + segments[0].centre) * .5;
    const V slope = (segments[last].centre - segments[0].centre) * (1 / span);
    // The apparent cross-track movement of a peak often just reflects the
    // spacing between flight lines. Include a seed with that component removed.
    const auto& leg = segments[0].data.samples;
    V along = leg.back().sensor - leg.front().sensor;
    along[2] = 0;
    along = along * (1 / norm(along));
    const V course = along * dot(along, slope);
    for (const V& velocity : {V{}, slope, course, slope - course}) {
        Chain candidate{};
        double local = invalid;
        State seedState{};
        auto attempt = [&](State s) {
            for (int i = 0; i < model.n; ++i) {
                const auto& seg = segments[i];
                if (!candidate[i].compute(seg, {s.p + s.v * (seg.time - mid), s.v}))
                    return;
            }
            const double loss = model.cost(candidate);
            if (loss < local) {
                local = loss;
                seedState = s;
            }
            if (loss < optimum) {
                optimum = loss;
                best = candidate;
            }
        };
        for (int i = -2; i <= 2; ++i)
            for (int j = -2; j <= 2; ++j)
                for (int h = 0; h <= 3; ++h)
                    attempt({{centre[0] + i * .5 * scale, centre[1] + j * .5 * scale, -.5 * h * scale},
                             {velocity[0], velocity[1], 0}});
        if (!std::isfinite(local))
            continue;
        for (double step = .25 * scale; step > .01; step *= .5) {
            for (int round = 0; round < 3; ++round) {
                const double start = local;
                for (int j = 0; j < 6; ++j)
                    for (double sign : {-1., 1.}) {
                        auto trial = seedState;
                        if (j < 3)
                            trial.p[j] += sign * step;
                        else
                            trial.v[j - 3] += sign * step / span;
                        attempt(trial);
                    }
                if (start == local)
                    break;
            }
        }
    }
}

using Draws = std::array<std::vector<double>, 6>;

// Keep the paired posterior draws intact until all cross terms have been
// accumulated. The per-axis median calculation below reorders each vector.
std::array<V, 3> projectedCovariance(const Draws& draws)
{
    const auto count = draws[0].size();
    if (count < 2) {
        return {};
    }
    const auto mean = [&](int axis) { return std::accumulate(draws[axis].begin(), draws[axis].end(), 0.) / count; };
    const double east = mean(0), north = mean(1), ve = mean(3), vn = mean(4);
    V position{}, cross{}, velocity{};
    for (size_t i = 0; i < count; ++i) {
        const double x = draws[0][i] - east, y = draws[1][i] - north;
        const double u = draws[3][i] - ve, v = draws[4][i] - vn;
        position = position + V{x * x, x * y, y * y};
        cross = cross + V{2 * x * u, x * v + y * u, 2 * y * v};
        velocity = velocity + V{u * u, u * v, v * v};
    }
    const double scale = 1. / (count - 1);
    return {position * scale, cross * scale, velocity * scale};
}

Chain sample(const Posterior& model, Chain current, Solution& result)
{
    const int n = model.n;
    const int steps = 1600 + 800 * n, warm = steps * 2 / 5;
    std::mt19937 rng(271828u + static_cast<unsigned>(model.segments[n - 1].data.id));
    std::normal_distribution<double> gaussian;
    std::uniform_real_distribution<double> uniform;
    std::array<double, lag> scale{1., 1., 1., 1.};
    std::array<int, lag> accepted{};
    std::array<Draws, lag> draws;
    for (int k = 0; k < n; ++k)
        for (auto& v : draws[k])
            v.reserve(static_cast<size_t>(steps - warm) / n + 1);
    double loss = model.cost(current);
    Chain best = current;
    double minimum = loss;
    for (int i = 0; i < steps; ++i) {
        const int k = i % n;
        const Block old = current[k];
        State proposed = old.state;
        const double width = scale[k] * (k + 1 == n ? 1. : .5);
        for (int j = 0; j < 3; ++j) {
            proposed.p[j] += gaussian(rng) * width * (j == 2 ? .3 : .5);
            proposed.v[j] += gaussian(rng) * width * (j == 2 ? .01 : .03);
        }
        const double next = current[k].compute(model.segments[k], proposed) ? model.cost(current) : invalid;
        if (next < loss || uniform(rng) < std::exp(loss - next)) {
            loss = next;
            ++accepted[k];
            if (next < minimum) {
                best = current;
                minimum = next;
            }
        } else
            current[k] = old;
        if (i < warm) {
            if ((i / n + 1) % 50 == 0) {
                scale[k] = std::clamp(scale[k] * (accepted[k] < 10 ? .7 : accepted[k] > 18 ? 1.35 : 1.), .05, 3.);
                accepted[k] = 0;
            }
        } else {
            for (int j = 0; j < 3; ++j) {
                draws[k][j].push_back(current[k].state.p[j]);
                draws[k][3 + j].push_back(current[k].state.v[j]);
            }
        }
    }
    result.horizontalCovariance = projectedCovariance(draws[n - 1]);
    auto& out = result.estimates;
    Chain median = best;
    for (int k = 0; k < n; ++k) {
        State s;
        for (int j = 0; j < 6; ++j) {
            auto& v = draws[k][j];
            const double mean = std::accumulate(v.begin(), v.end(), 0.) / v.size();
            double variance = 0;
            for (double x : v)
                variance += sq(x - mean);
            auto middle = v.begin() + static_cast<std::ptrdiff_t>(v.size() / 2);
            std::nth_element(v.begin(), middle, v.end());
            (j < 3 ? s.p : s.v)[j % 3] = *middle;
            (j < 3 ? out[k].positionStd : out[k].velocityStd)[j % 3] = std::sqrt(variance / v.size());
        }
        if (!median[k].compute(model.segments[k], s))
            return best;
    }
    return model.cost(median) <= minimum + .25 * n ? median : best;
}
}  // namespace

Solution solve(const Solution& prior, const Pass& pass)
{
    Posterior model;
    const auto& previous = prior.estimates;
    const int k = std::min(static_cast<int>(previous.size()), lag - 1);
    model.n = k + 1;
    if (k)
        model.history = previous.data() + previous.size() - k;
    auto& incoming = model.segments[k];
    incoming.data = pass;
    if (!incoming.prepare())
        return {};
    if (k) {
        const auto& last = previous.back();
        const double dt = incoming.time - last.time;
        // Consecutive legs may share a few interpolated knots at the turn.
        // Overlap beyond 1/8 of a window is not independent evidence.
        if (pass.id <= last.pass.id || dt < .5 || pass.samples[4].time < last.pass.samples.back().time)
            return {};
        const auto gap = incoming.centre - last.position;
        const double radius = 2 * incoming.scale;
        if (std::max(std::abs(gap[0]), std::abs(gap[1])) > radius + maxSpeed * dt)
            return {};
        if (previous.size() > 1 && horizontal(gap - last.velocity * dt) > radius + 6 + .6 * dt)
            return {};
    }
    model.mmi = incoming.mmi;
    Chain chain{};
    for (int i = 0; i < k; ++i) {
        const auto& e = model.history[i];
        auto& segment = model.segments[i];
        segment.data = e.pass;
        if (!segment.prepare() || !chain[i].compute(segment, {e.position, e.velocity}))
            return {};
        model.mmi = std::max(model.mmi, segment.mmi);
    }
    if (!seed(model, chain))
        return {};
    recover(model, chain);
    Solution result;
    result.estimates.resize(model.n);
    chain = sample(model, chain, result);
    if (!std::isfinite(model.cost(chain, &result.moment)))
        return {};
    for (int i = 0; i <= k; ++i) {
        auto& estimate = result.estimates[i];
        estimate.pass = i == k ? pass : model.history[i].pass;
        estimate.time = model.segments[i].time;
        estimate.position = chain[i].state.p;
        estimate.velocity = chain[i].state.v;
        const auto& stat = chain[i].stats;
        result.fit = 1 - stat.residual(result.moment) / stat.q;
        if (result.fit < .70)
            return {};
        if (i) {
            const auto& prev = result.estimates[i - 1];
            const double dt = estimate.time - prev.time;
            const auto residual = estimate.position - prev.position - (estimate.velocity + prev.velocity) * (.5 * dt);
            if (norm(residual) > 4 * std::clamp(std::hypot(.5, .03 * dt), .8, 6.) ||
                norm(estimate.velocity - prev.velocity) > .9)
                return {};
        }
    }
    return result;
}
}  // namespace McJre
