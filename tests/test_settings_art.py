"""Regression checks for the baked Camera Settings animations. Requires NumPy and Pillow."""
from pathlib import Path
import sys
import unittest

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "art"))
import build_studio_art as art


class SettingsArt(unittest.TestCase):
    def test_crossing_planes_resolve_per_pixel_in_both_orders(self):
        square = [(0, 0), (8, 0), (8, 6), (0, 6)]
        # Two quads with the same mean depth, one receding as the other approaches.
        faces = [((-1, 1, 0), 0, 30), ((1, 1, 0), 8, 90)]
        for order in (faces, faces[::-1]):
            pixels = np.zeros((6, 8), np.uint8)
            depth = np.full((6, 8), np.inf)
            for normal, origin, value in order:
                art.paint_face(pixels, depth, square, normal, origin, 1, value)
            np.testing.assert_array_equal(pixels, [[30]*4 + [90]*4]*6)

    def test_exposure_markings_survive_rotation(self):
        # Sample the middle of each raised symbol while that face is visible.
        atlas = Image.open(ROOT / "ue4ss/Mods/VHOLUMEPhotoCamera/Assets/Studio/exposure.png")
        for frame in range(48):
            yaw = frame * art.tau / 48 + .24
            if abs(art.cos(yaw)) < .45:
                continue
            y = -.285 if art.cos(yaw) > 0 else .285
            for x, z in ((-.32,.29), (.32,-.29)):
                u = art.cos(yaw)*x - art.sin(yaw)*y
                v = .94*z + .342*(art.sin(yaw)*x + art.cos(yaw)*y)
                i = int((frame%8*112 + 56 + u*35)*2)
                j = int((frame//8*96 + 46 - v*35)*2)
                self.assertGreater(atlas.getpixel((i,j))[0], 110, (frame, x))

    def test_complete_loops(self):
        for name in art.objects():
            path = ROOT / "ue4ss/Mods/VHOLUMEPhotoCamera/Assets/Studio" / (name + ".png")
            with Image.open(path) as atlas:
                self.assertEqual(atlas.size, (1792, 1152), name)
                alpha = np.asarray(atlas.getchannel('A')).reshape(6,192,8,224)
                self.assertTrue(((alpha > 220).sum(axis=(1,3)) > 300).all(), name)
                self.assertFalse(alpha[:,[0,-1],:,:].any(), name)
                self.assertFalse(alpha[:,:,:,[0,-1]].any(), name)


if __name__ == "__main__":
    unittest.main()