"""Offline atlas packer regression tests, independent of Blender."""
import unittest

from PIL import Image
from pack_ranged import validate, FRAME, png_digest


class PackContract(unittest.TestCase):
    def setUp(self):
        self.art=Image.new("RGBA",FRAME)
        self.art.paste((83,71,63,255),(46,27,98,122))
        self.mask=Image.new("RGBA",FRAME)
        self.mask.paste((255,0,0,255),(46,27,58,122))
        self.mask.paste((0,0,0,255),(58,27,98,122))

    def test_valid_rgba_and_team_semantics(self):
        q=validate(self.art,self.mask,"valid")
        self.assertEqual(q["bbox"],(46,27,98,122))
        self.assertEqual(q["sha256"],png_digest(self.art))
        self.assertAlmostEqual(q["team_r"],12/52,places=4)

    def test_reject_bad_mask_alpha(self):
        self.mask.putpixel((47,28),(255,0,0,2))
        with self.assertRaisesRegex(ValueError,"mask alpha"):
            validate(self.art,self.mask,"invalid")

    def test_reject_blue_semantic_channel(self):
        self.mask.putpixel((48,29),(255,0,1,255))
        with self.assertRaisesRegex(ValueError,"mask blue"):
            validate(self.art,self.mask,"invalid")

    def test_reject_atlas_cell_edge(self):
        self.art.putpixel((1,14),(52,65,88,255))
        self.mask.putpixel((1,14),(0,0,0,255))
        with self.assertRaisesRegex(ValueError,"margin"):
            validate(self.art,self.mask,"invalid")

    def test_reject_empty_frame(self):
        z=Image.new("RGBA",FRAME)
        with self.assertRaisesRegex(ValueError,"empty frame"):
            validate(z,z,"invalid")

    def test_reject_wrong_size(self):
        with self.assertRaisesRegex(ValueError,"frame size"):
            validate(self.art,Image.new("RGBA",(192,145)),"invalid")


if __name__=="__main__":
    unittest.main()
