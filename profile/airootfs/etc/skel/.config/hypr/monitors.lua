-- NORD DECK OS: the Steam Deck LCD panel is portrait-native (800x1280).
-- transform 3 rotates 90° CCW to landscape (matches gamescope --force-orientation left).
hl.monitor({ output = "eDP-1", mode = "preferred", position = "0x0", scale = 1, transform = 3 })
-- External display (dock): above the internal panel.
hl.monitor({ output = "DP-1", mode = "preferred", position = "auto-up", scale = 1 })
