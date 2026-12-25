"""Where every courtyard building breaks: one entry per painted picture of
assets/art/fortress/citadel. All points are pixels of that picture.

stone, roof, wood: colours of the debris, taken from the picture itself.
cover: what the roof sheds ("tile", "sheet" for metal, "cloth" for a tent).
light: a hole in the roof through which the battens show.
heavy: the part of the roof and wall that is gone; `sky` is the piece of it above the inside
    of the house, where nothing is left at all.
ruin: the broken upper line of the walls that still stand, left to right.
keep: pieces that stand above that line (a chimney, a gable), each a polygon.
cracks: polylines on the wall. burnt: how light the standing part stays under the soot. dead: ellipses (x, y, rx, ry) where a fire has gone out.
pile: where the heavy stage's debris lies at the foot, (x0, x1).
share: of the debris, up to the first number blocks, up to the second roofing, the rest timber.
timber: a hut, not masonry: it breaks in splinters and has no wall core to show.
atlas: the picture is this cell (x, y, width, height) of a camp atlas (`sheet`, or CAMP);
    only its ruin is made
    (the damaged stages of the expedition's huts were turned down, STRUCTURE_DAMAGE.md).
"""

CAMP_WORKS = "assets/art/fortress/camp/"
CAMP = "assets/art/fortress/camp/factions/erenwald_bodies.png"

SPECS = {
    "smithy": dict(
        stone="b3a184", roof="5b6480", wood="80542f", cover="tile",
        light=[(66, 96), (118, 90), (124, 132), (72, 138)],
        heavy=[(48, 58), (188, 58), (190, 172), (150, 214), (92, 196), (62, 150)],
        sky=[(56, 40), (186, 40), (168, 92), (118, 124), (78, 96)],
        ruin=[(2, 262), (40, 238), (84, 256), (112, 214), (150, 232), (196, 170), (274, 172),
              (292, 226), (322, 250), (356, 272)],
        keep=[[(200, 74), (232, 58), (264, 84), (274, 190), (194, 190)]],
        cracks=[[(118, 178), (126, 204), (116, 226), (128, 252)]],
        dead=[(233, 252, 50, 36)], pile=(26, 150)),
    "guild": dict(
        stone="d3bf96", roof="6c4e86", wood="7a5230", cover="sheet",
        light=[(250, 178), (300, 176), (306, 220), (262, 226)],
        heavy=[(196, 30), (264, 96), (266, 160), (338, 158), (360, 236), (322, 262), (262, 236),
               (236, 188), (196, 150), (184, 90)],
        sky=[(196, 10), (300, 60), (352, 150), (344, 190), (298, 212), (258, 174), (222, 128),
             (192, 76)],
        ruin=[(0, 236), (44, 224), (66, 262), (104, 246), (134, 262), (146, 204), (186, 186),
              (228, 206), (244, 262), (280, 290), (318, 318), (380, 336)],
        keep=[],
        cracks=[[(300, 262), (292, 284), (304, 300)], [(84, 250), (94, 268)]],
        dead=[], pile=(262, 372)),
    "infirmary": dict(
        stone="d0b98d", roof="4b7a62", wood="7a5230", cover="sheet",
        light=[(276, 60), (322, 56), (330, 98), (284, 104)],
        heavy=[(258, -8), (376, -8), (374, 126), (356, 166), (308, 158), (266, 140), (250, 84)],
        sky=[(262, -8), (376, -8), (368, 78), (322, 106), (284, 84), (262, 52)],
        ruin=[(0, 204), (34, 184), (62, 168), (96, 206), (124, 132), (142, 112), (232, 110),
              (252, 150), (268, 206), (306, 222), (344, 240), (390, 250)],
        keep=[],
        cracks=[[(330, 150), (322, 176), (334, 196)]],
        dead=[], pile=(268, 384)),
    "market": dict(
        stone="d8c08f", roof="a14a30", wood="7d532f", cover="tile",
        light=[(76, 84), (122, 80), (128, 120), (82, 126)],
        heavy=[(54, 54), (148, 54), (150, 158), (118, 198), (70, 190), (44, 154), (40, 100)],
        sky=[(48, 40), (146, 40), (136, 92), (96, 116), (60, 96)],
        ruin=[(0, 236), (26, 214), (48, 252), (112, 262), (138, 206), (150, 150), (170, 104),
              (232, 116), (256, 160), (268, 214), (290, 262), (350, 256), (378, 226), (409, 246)],
        keep=[],
        cracks=[[(66, 166), (76, 184)], [(196, 116), (188, 140), (202, 156)]],
        dead=[], pile=(18, 130)),
    "market_2": dict(
        stone="d8c08f", roof="a14a30", wood="7d532f", cover="tile",
        light=[(196, 60), (228, 58), (234, 88), (200, 92)],
        heavy=[(184, 40), (250, 38), (274, 112), (356, 128), (372, 158), (300, 168), (232, 148),
               (190, 104)],
        sky=[(188, 20), (262, 20), (372, 110), (362, 146), (290, 134), (240, 104), (196, 74)],
        ruin=[(0, 182), (22, 160), (40, 194), (84, 198), (98, 140), (110, 92), (150, 84),
              (172, 116), (188, 176), (250, 200), (300, 196), (340, 204), (380, 212)],
        keep=[],
        cracks=[[(222, 118), (230, 138)]],
        dead=[], pile=(196, 372)),
    "war_school": dict(
        stone="c9beaa", roof="6b6e72", wood="6e492b", cover="tile",
        light=[(196, 36), (236, 34), (240, 66), (202, 70)],
        heavy=[(180, -8), (304, -8), (292, 82), (268, 118), (222, 112), (188, 88), (172, 48)],
        sky=[(184, -8), (304, -8), (284, 52), (246, 70), (208, 54), (188, 34)],
        ruin=[(0, 116), (24, 98), (56, 104), (84, 142), (112, 118), (190, 124), (212, 152),
              (252, 160), (290, 158), (320, 168)],
        keep=[],
        cracks=[[(244, 112), (252, 134), (242, 150)]],
        dead=[], pile=(192, 306)),
    "income_house": dict(
        stone="cbb08a", roof="9c5138", wood="6b4526", cover="tile",
        light=[(268, 78), (326, 74), (332, 122), (276, 130)],
        heavy=[(236, 36), (388, 36), (418, 148), (402, 240), (352, 262), (300, 226), (262, 160),
               (228, 96)],
        sky=[(240, 16), (396, 16), (412, 118), (366, 172), (310, 150), (272, 112), (246, 70)],
        ruin=[(0, 236), (40, 206), (72, 214), (104, 262), (170, 286), (236, 300), (300, 316),
              (352, 306), (396, 344), (477, 372)],
        keep=[],
        cracks=[[(330, 262), (318, 292), (334, 316)]],
        dead=[], pile=(284, 432)),
    "income_house_slate": dict(
        stone="c9b089", roof="5e6a80", wood="6b4526", cover="tile",
        light=[(248, 74), (308, 70), (314, 116), (256, 124)],
        heavy=[(222, 32), (372, 32), (404, 146), (398, 246), (346, 266), (290, 226), (252, 156),
               (216, 92)],
        sky=[(226, 12), (382, 12), (398, 116), (354, 172), (300, 148), (262, 108), (232, 68)],
        ruin=[(0, 222), (44, 192), (84, 206), (112, 258), (180, 280), (246, 304), (296, 318),
              (346, 310), (392, 346), (478, 374)],
        keep=[],
        cracks=[[(316, 262), (304, 290), (320, 312)]],
        dead=[], pile=(272, 418)),
    "house_2": dict(
        stone="c4ad84", roof="6f6a40", wood="6e4a2a", cover="tile",
        light=[(140, 62), (176, 60), (178, 96), (142, 100)],
        heavy=[(166, 32), (282, 34), (302, 126), (356, 178), (330, 206), (262, 178), (196, 136),
               (160, 84)],
        sky=[(170, 10), (300, 14), (356, 166), (318, 186), (258, 134), (212, 104), (180, 68)],
        ruin=[(0, 214), (44, 178), (76, 162), (106, 200), (150, 212), (196, 196), (242, 212),
              (290, 236), (336, 244), (380, 252)],
        keep=[],
        cracks=[[(232, 150), (240, 176), (228, 196)]],
        dead=[(294, 144, 14, 18)], pile=(206, 356)),
    "quarry": dict(
        stone="a9a49a", roof="a9a49a", wood="80562f", cover="none",
        light=[], heavy=[(108, 0), (262, 0), (250, 96), (196, 104), (128, 100)],
        sky=[(100, -10), (280, -10), (262, 88), (198, 106), (120, 108)],
        ruin=[(0, 132), (18, 124), (60, 118), (96, 128), (142, 116), (210, 110), (262, 116),
              (320, 130)],
        keep=[], cracks=[[(150, 126), (160, 148), (150, 168)], [(36, 140), (46, 166)]],
        dead=[], pile=(150, 262)),
    "mercenary_camp": dict(
        stone="8a7258", roof="7c5c42", wood="7a5230", cover="cloth",
        light=[(66, 82), (92, 78), (96, 104), (70, 108)],
        heavy=[(206, 40), (320, 40), (320, 150), (276, 150), (246, 120), (214, 128)],
        sky=[(200, 30), (330, 30), (322, 146), (280, 150), (250, 116), (216, 118)],
        ruin=[(0, 176), (22, 112), (44, 96), (66, 72), (84, 62), (98, 92), (118, 122),
              (150, 150), (204, 156), (222, 130), (246, 118), (264, 138), (288, 160),
              (320, 180)],
        keep=[], cracks=[], dead=[], pile=(206, 312), timber=True),
    "warehouse": dict(
        stone="b9a27a", roof="4a5068", wood="7d4f2b", cover="tile",
        light=[(50, 60), (90, 54), (92, 80), (58, 90)],
        heavy=[(292, -8), (376, -8), (376, 146), (344, 166), (300, 128), (270, 82), (284, 30)],
        sky=[(294, -8), (393, -8), (393, 116), (346, 112), (308, 82), (296, 44)],
        ruin=[(0, 190), (30, 168), (62, 128), (112, 86), (142, 112), (176, 156), (212, 150),
              (250, 176), (300, 188), (344, 212), (396, 240)],
        keep=[], cracks=[[(326, 150), (318, 176), (330, 200), (322, 220)]], dead=[],
        pile=(278, 388)),
    "tiltyard": dict(
        stone="8a7a62", roof="7c2f27", wood="6b4a32", cover="cloth", timber=True, share=(.04, .3),
        light=[(300, 62), (326, 58), (334, 82), (318, 100), (302, 92)],
        heavy=[(330, -8), (443, -8), (420, 142), (398, 160), (362, 142), (338, 150), (318, 112)],
        sky=[(330, -8), (443, -8), (443, 126), (392, 118), (348, 92), (322, 66)],
        ruin=[(0, 226), (60, 212), (74, 170), (96, 158), (104, 206), (140, 200), (160, 168),
              (196, 190), (230, 150), (262, 168), (300, 206), (352, 212), (400, 232), (443, 240)],
        keep=[], cracks=[], dead=[], pile=(290, 420)),
    "expedition_erenwald_barracks": dict(
        atlas=(2, 2, 320, 221), timber=True, share=(.1, .5),
        stone="8c8272", roof="8a5f46", wood="7a4f33", cover="tile", light=[], heavy=[], sky=[],
        ruin=[(0, 128), (22, 92), (56, 58), (84, 34), (98, 78), (122, 112), (150, 142),
              (186, 150), (214, 172), (246, 160), (284, 124), (306, 116), (320, 150)],
        keep=[], cracks=[], dead=[], pile=(0, 0)),
    "expedition_erenwald_workshop": dict(
        atlas=(326, 2, 320, 195), timber=True, share=(.36, .7),
        stone="a29a88", roof="6f7a6e", wood="6b4530", cover="tile", light=[], heavy=[], sky=[],
        ruin=[(0, 146), (30, 126), (58, 142), (100, 124), (110, 60), (134, 44), (164, 66),
              (188, 74), (202, 124), (240, 148), (284, 122), (320, 160)],
        keep=[], cracks=[], dead=[(145, 124, 34, 24)], pile=(0, 0)),
    "expedition_erenwald_warehouse": dict(
        atlas=(650, 2, 320, 183), timber=True, share=(.04, .5),
        stone="8c8272", roof="96634a", wood="71482f", cover="tile", light=[], heavy=[], sky=[],
        ruin=[(0, 116), (18, 88), (40, 74), (74, 102), (120, 122), (160, 112), (196, 100),
              (222, 60), (250, 46), (274, 88), (320, 124)],
        keep=[], cracks=[], dead=[], pile=(0, 0)),
    "expedition_erenwald_infirmary": dict(
        atlas=(2, 236, 320, 227), timber=True, share=(.1, .5),
        stone="8c8272", roof="a07a5c", wood="7a4f33", cover="tile", light=[], heavy=[], sky=[],
        ruin=[(0, 160), (26, 142), (56, 158), (90, 140), (112, 92), (130, 54), (158, 56),
              (186, 84), (206, 108), (216, 158), (250, 168), (286, 130), (320, 150)],
        keep=[], cracks=[], dead=[], pile=(0, 0)),
    "works_barracks": dict(
        sheet=CAMP_WORKS + "works_barracks.png", atlas=(0, 0, 320, 221), timber=True, share=(.03, .4),
        stone="8c8272", roof="6e3029", wood="7d5331", cover="cloth", light=[], heavy=[], sky=[],
        ruin=[(0, 170), (16, 96), (30, 8), (48, 26), (58, 62), (74, 104), (92, 140),
              (126, 156), (150, 150), (158, 126), (172, 160), (230, 172), (272, 156),
              (286, 132), (304, 160), (320, 186)],
        keep=[], cracks=[], burnt=.62, dead=[(12, 110, 14, 22)], pile=(0, 0)),
    "works_infirmary": dict(
        sheet=CAMP_WORKS + "works_infirmary.png", atlas=(0, 0, 320, 227), timber=True, share=(.03, .4),
        stone="8c8272", roof="8a7a64", wood="7d5331", cover="cloth", light=[], heavy=[], sky=[],
        ruin=[(0, 170), (30, 60), (50, 2), (72, 34), (84, 84), (98, 136), (120, 160),
              (180, 166), (230, 150), (262, 160), (278, 132), (300, 150), (320, 190)],
        keep=[], cracks=[], burnt=.62, dead=[], pile=(0, 0)),
    "works_market": dict(
        sheet=CAMP_WORKS + "works_market.png", atlas=(0, 0, 320, 219), timber=True, share=(.03, .4),
        stone="8c8272", roof="66656c", wood="7d5331", cover="cloth", light=[], heavy=[], sky=[],
        ruin=[(0, 150), (28, 118), (40, 90), (54, 132), (100, 146), (150, 152),
              (204, 146), (236, 108), (256, 52), (276, 2), (296, 46), (320, 130)],
        keep=[], cracks=[], burnt=.62, dead=[(28, 98, 16, 22)], pile=(0, 0)),
    "works_guild": dict(
        sheet=CAMP_WORKS + "works_guild.png", atlas=(0, 0, 320, 230), timber=True, share=(.03, .4),
        stone="8c8272", roof="54364a", wood="7d5331", cover="cloth", light=[], heavy=[], sky=[],
        ruin=[(0, 130), (14, 74), (36, 40), (60, 4), (78, 44), (90, 92), (112, 142),
              (160, 158), (196, 140), (214, 120), (236, 150), (276, 178), (300, 150),
              (320, 190)],
        keep=[], cracks=[], burnt=.62, dead=[], pile=(0, 0)),
    "works_warehouse": dict(
        sheet=CAMP_WORKS + "works_warehouse.png", atlas=(0, 0, 320, 183), timber=True, share=(.03, .4),
        stone="8c8272", roof="6e604d", wood="7d5331", cover="cloth", light=[], heavy=[], sky=[],
        ruin=[(0, 110), (20, 46), (40, 36), (58, 72), (90, 104), (130, 118), (176, 126),
              (214, 112), (246, 100), (276, 112), (320, 146)],
        keep=[], cracks=[], burnt=.62, dead=[], pile=(0, 0)),
}
