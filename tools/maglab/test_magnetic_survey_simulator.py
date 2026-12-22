"""Run with python3 -m unittest discover -s tools/maglab -p test_magnetic_survey_simulator.py."""
import binascii
import random
import struct
import unittest

import magnetic_survey_simulator as mag


class SurveySimulatorTest(unittest.TestCase):
    def setUp(self):
        self.args = dict(sample_id=65535, elapsed=1.2, base_lat=35.765556, base_lon=119.951111,
                         radius_m=0, altitude_m=-12.34, angle=0.0, rng=random.Random(1))

    def test_fusion(self):
        values = mag.scalar_values(**self.args)
        values[2] = "201530.12"
        values[13:16] = ["-12.34", "23.45", "-0.01"]
        frame = mag.make_frame(values, "scalar-hex")
        self.assertEqual(len(frame), 109)
        self.assertEqual(frame[:5], bytes.fromhex("AA 55 6D 01 05"))
        self.assertEqual(struct.unpack_from("<IiiiB", frame, 5), (20153012, 357655560, 1199511110, -1234, 3))
        self.assertEqual(struct.unpack_from("<3i", frame, 36), (1000, -500, 200))
        self.assertEqual(struct.unpack_from("<hhH", frame, 50), (-1234, 2345, 35999))
        self.assertEqual(struct.unpack_from("<3iH", frame, 92), (10, 20, 9810, 65535))
        self.assertEqual(frame[-3:], struct.pack(">HB", binascii.crc_hqx(frame[:106], 0), 255))
        values[1] = "65536"
        self.assertEqual(mag.make_frame(values, "scalar-hex")[104:106], bytes(2))

    def test_text_protocols(self):
        for protocol, factory, count in [("scalar", mag.scalar_values, 24), ("vector", mag.vector_values, 25)]:
            frame = mag.make_frame(factory(**self.args), protocol)
            self.assertTrue(frame.startswith(b"UU+") and frame.endswith(b"\n"))
            self.assertEqual(len(frame.split(b"+")), count)
            self.assertGreaterEqual(int(frame.split(b"+")[6]), 1)


if __name__ == "__main__":
    unittest.main()
