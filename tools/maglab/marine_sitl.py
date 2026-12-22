"""Local scalar/vector survey demo, slaved to Copter or QuadPlane SITL. Drop samples if the link goes stale."""
import argparse
import contextlib
import csv
import json
import math
import os
from pathlib import Path
import random
import signal
import socket
import subprocess
import sys
import tempfile
import time

import magnetic_survey_simulator as mag


# Touching this local marker stops only marine_sitl instances started before it.
STOP_FILE = Path(__file__).resolve().parents[2] / 'build' / '.marine_sitl_stop'


def stopped(start_ns):
    try:
        return STOP_FILE.stat().st_mtime_ns >= start_ns
    except FileNotFoundError:
        return False


def home_position(value):
    try:
        lat, lon, altitude, heading = map(float, value.split(','))
    except ValueError:
        raise argparse.ArgumentTypeError('use LAT,LON,ALT_M,HEADING_DEG') from None
    if not (-90 < lat < 90 and -180 <= lon <= 180 and math.isfinite(altitude) and 0 <= heading < 360):
        raise argparse.ArgumentTypeError('invalid WGS84 home or heading')
    return f'{lat:.7f},{lon:.7f},{altitude:g},{heading:g}'


def survey_stream(start_ns, args, proc=None):
    scalar = args.protocol != 'vector'
    make_values = mag.scalar_values if scalar else mag.vector_values
    port = mag.SCALAR_DEFAULT_PORT if scalar else mag.VECTOR_DEFAULT_PORT
    hz = args.rate
    state = mag.SitlTelemetry('udpin:127.0.0.1:14552')
    rng = random.Random(1)
    start = time.monotonic()
    count = 0
    previous = None
    with contextlib.ExitStack() as stack:
        stack.callback(state._master.close)
        sock = stack.enter_context(socket.socket(socket.AF_INET, socket.SOCK_DGRAM))
        writer = None
        if args.record:
            output = stack.enter_context(args.record.open('x', encoding='utf-8', newline='', buffering=1))
            writer = csv.writer(output)
            # Match the MagLab DataRecorder format for compensation and 3D replay.
            common = ['时间(HHMMSS.ms)', '经度(°)', '纬度(°)', '海拔高度(m)', '定位类型', '激光雷达高度(m)']
            axes = [f'陀螺仪{k}(°/s)' for k in 'XYZ'] + [f'加速度{k}(m/s²)' for k in 'XYZ']
            attitude = ['翻滚角(°)', '俯仰角(°)', '偏航角(°)']
            if scalar:
                field = ['光泵1(nT)', '光泵2(nT)'] + [f'磁通门{k}(nT)' for k in 'XYZ']
                writer.writerow(common + field + attitude + ['卫星数', '气压高度(m)', 'column1', 'column2', 'column3'] + axes)
            else:
                field = [f'磁通门{n}_{k}(nT)' for n in (1, 2) for k in 'XYZ']
                writer.writerow(common + field + axes + attitude + ['计数', 'CRC16'])
        print(f'{args.protocol} -> UDP 127.0.0.1:{port} at {hz} Hz', flush=True)
        while (proc is None or proc.poll() is None) and not stopped(start_ns):
            tick = time.monotonic()
            state.update()
            stream = state._master.messages
            gps = stream.get('GPS_RAW_INT')
            valid = (state.valid and (state.lat or state.lon) and gps and gps.fix_type >= 3
                     and all(k in stream and stream[k].get_srcSystem() == args.sysid and
                             abs(time.time() - stream[k]._timestamp) < 2
                             for k in ('GPS_RAW_INT', 'ATTITUDE', 'GLOBAL_POSITION_INT')))
            if valid:
                elapsed = tick - start
                data = make_values(sample_id=count + 1, elapsed=elapsed, base_lat=state.lat,
                                   base_lon=state.lon, radius_m=0, altitude_m=state.alt,
                                   angle=elapsed * 0.08, rng=rng, telemetry=state)
                # The recorder declares HHMMSS.ms and the scalar parser expects an integer fix.
                now = time.time()
                data[2] = time.strftime('%H%M%S', time.gmtime(now)) + f'.{int(now * 1000) % 1000:03d}'
                if args.protocol == 'scalar-hex':
                    data[2] = mag.utc_sample_time()
                data[6] = str(gps.fix_type)
                if not scalar:
                    # Timestamp and GPS fix changed after generating the vector frame.
                    data[1] = str(len('+'.join(data[2:-1])))
                    data[-1] = f"{mag._crc16_ccitt('+'.join(data[:-1]).encode('ascii')):04X}"
                sock.sendto(mag.make_frame(data, args.protocol), ('127.0.0.1', port))
                if writer:
                    # Legacy scalar UDP omits the recorder's three reserved fields.
                    reserve = [0, 0, 0] if args.protocol == 'scalar-hex' else ['', '', '']
                    writer.writerow(data[2:18] + reserve + data[18:] if scalar else data[2:])
                count += 1
                if not previous or count % 50 == 0:
                    readings = (f'S1={data[8]} S2={data[9]} D={float(data[8])-float(data[9]):.3f}'
                                if scalar else f'FG1={data[8:11]} FG2={data[11:14]}')
                    print(f'{count} sent, fix {gps.fix_type}, {data[4]}, {data[3]}, {data[5]} m, '
                          f'{readings}', flush=True)
                if args.samples and count >= args.samples:
                    return
            elif previous is not False:
                print('SITL waiting for fresh GPS and attitude', flush=True)
            previous = bool(valid)
            time.sleep(max(0, 1 / hz - (time.monotonic() - tick)))


def run_console(sysid):
    # Keep the mode map, MAVProxy start-up files and simulation logs out of the real GCS profile.
    from pymavlink import mavutil

    proxy = Path(sys.executable).with_name('mavproxy.py')
    if not proxy.is_file():
        raise SystemExit(f'MAVProxy not installed in this environment: {proxy}')
    with tempfile.TemporaryDirectory(prefix='maglab-console-') as tmp:
        config = Path(tmp) / '.pymavlink'
        config.mkdir()
        # Older pymavlink knows ArduPlane modes but not the VTOL_FIXEDROTOR heartbeat.
        (config / 'custom_mode_map.json').write_text(json.dumps({22: mavutil.mode_mapping_apm}))
        return subprocess.call([sys.executable, str(proxy), '--master=udpin:127.0.0.1:14553',
                                f'--target-system={sysid}', '--source-system=255', '--cmd=set requireexit True'],
                               cwd=tmp, env=dict(os.environ, HOME=tmp, MPLCONFIGDIR=tmp))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ardupilot', type=Path, default=Path(__file__).resolve().parents[3] / 'ardupilot')
    parser.add_argument('--home', type=home_position, default='35.765556,119.951111,1,0',
                        metavar='LAT,LON,ALT_M,HEADING_DEG', help='SITL WGS84 home')
    parser.add_argument('--airframe', choices=('copter', 'quadplane'), default='copter')
    parser.add_argument('--console', action='store_true', help='open a separate MAVProxy console for --mavproxy')
    parser.add_argument('--mavproxy', action='store_true', help='also stream to a local MAVProxy on UDP 14553')
    parser.add_argument('--protocol', choices=('scalar', 'scalar-hex', 'vector'), default='scalar')
    parser.add_argument('--stream-only', '--scalar-only', action='store_true', help='read the selected airframe from an existing SITL')
    parser.add_argument('--record', type=Path, metavar='FILE.csv', help='write a new compensation input CSV')
    parser.add_argument('--samples', type=int, default=0, help='stop after N valid samples, 0 for continuous')
    parser.add_argument('--sitl-only', action='store_true', help='launch SITL without starting the survey stream')
    parser.add_argument('--rate', type=int, default=5, choices=range(1, 21), help='survey sampling rate in Hz')
    parser.add_argument('--stop', action='store_true', help='stop the local marine SITL and survey scripts')
    args = parser.parse_args()
    quadplane = args.airframe == 'quadplane'
    args.sysid = 42 if quadplane else 41
    if args.stop:
        STOP_FILE.parent.mkdir(exist_ok=True)
        STOP_FILE.touch()
        return
    if args.console:
        if args.stream_only or args.sitl_only or args.mavproxy or args.record or args.samples:
            parser.error('use --console in a second terminal with only --airframe')
        raise SystemExit(run_console(args.sysid))
    if args.stream_only and args.mavproxy:
        parser.error('--mavproxy requires an SITL launch')
    start_ns = time.time_ns()
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    if args.samples < 0:
        parser.error('--samples must be non-negative')
    if args.record and args.record.exists():
        parser.error(f'file already exists: {args.record}')
    if args.sitl_only and (args.stream_only or args.record or args.samples):
        parser.error('Select only one component or omit both flags')
    if not args.sitl_only:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as check:
            check.bind(('127.0.0.1', 14552))
    if args.stream_only:
        survey_stream(start_ns, args)
        return
    root = args.ardupilot.resolve()
    binary = root / 'build/sitl/bin' / ('arduplane' if quadplane else 'arducopter')
    if not binary.is_file():
        parser.error(f'missing SITL executable: {binary}')
    frame = 'quadplane' if quadplane else 'quad'
    with tempfile.TemporaryDirectory(prefix='maglab-sitl-') as cwd:
        defaults = Path(cwd) / 'streams.parm'
        defaults.write_text("""MAV1_POSITION 5
MAV1_EXTRA1 10
MAV1_EXT_STAT 2
MAV1_EXTRA2 5
MAV2_POSITION 5
MAV2_EXTRA1 5
MAV2_EXT_STAT 2
MAV2_EXTRA2 2
""")
        # Only the disposable simulator profile advertises MAV_TYPE_VTOL_FIXEDROTOR.
        files = [defaults]
        if quadplane:
            profile = root / 'Tools/autotest/default_params/quadplane.parm'
            if not profile.is_file():
                parser.error(f'missing QuadPlane profile: {profile}')
            files.insert(0, profile)
            with defaults.open('a') as f:
                f.write('Q_MAV_TYPE 22\n')
        console = 'udpclient:127.0.0.1:14553' if args.mavproxy else 'none'
        print(f'{frame} SYSID {args.sysid} at {args.home} -> QGC UDP 14550', flush=True)
        proc = subprocess.Popen([str(binary), '--model', frame, '--home', args.home,
                                 '--defaults', ','.join(map(str, files)), '--serial0=udpclient:127.0.0.1:14550',
                                 '--serial1=udpclient:127.0.0.1:14552', f'--serial2={console}',
                                 '--sysid', str(args.sysid)], cwd=cwd)
        try:
            if args.sitl_only:
                while proc.poll() is None and not stopped(start_ns):
                    time.sleep(0.2)
            else:
                survey_stream(start_ns, args, proc)
            if proc.returncode:
                raise SystemExit(proc.returncode)
        finally:
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()


if __name__ == '__main__':
    with contextlib.suppress(KeyboardInterrupt):
        main()
