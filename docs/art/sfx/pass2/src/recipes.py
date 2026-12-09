"""Pass-2 recipes: every event as layers of trimmed CC0 recordings (pass2/sources/) and our own synthesis.

Method (adopted from the bought skill's analysis; structure only, no audio or code of his):
  - one dry mono ATTACK owner at 0 ms, never low-passed;
  - a BODY 12-34 ms later: high-pass ~110 Hz, light tanh drive (harmonics above 300 Hz), falling low-pass sweep;
  - the ball's own resonance (synth, 150-330 Hz) as phone weight; nothing is boosted at 60 Hz;
  - the sub only in its own file (the hitter's heavy spike);
  - power tiers get heavier (more body, lower, longer), never higher;
  - variations swap layers and timing first, then small per-layer pitch (build.py jitters +-0.35 st, +-0.6 dB,
    body +-1.5 ms from a seed derived from the take's name).

Every layer is normalised to unit ENERGY after its own processing, so gain_db is the layer's share of the hit's
energy (0 dB attack + -3 dB body = the body carries half the attack's energy), whatever the recording's crest.

L(src, gain_db, at_ms, **ops)   ops: st (pitch, semitones), peak_at / stop_after / build (whooshes), hp, lp, sweep=(f_start, f_end, tau_ms), hs=(f, dB),
                                tau (exp decay ms), drive (tanh amount), role ('attack' | 'body' | 'tex' | 'syn')
src 'syn:ball' / 'syn:sub' / 'syn:ping' / 'syn:rise' take p=dict(...) for synth2.
EVENTS[name] = dict(folder, kind, tier, profile, when, config, takes=[[layers], ...], post=dict(...))
post: hp (Hz), shape (attack dB), eq [(f, dB, q)], room (0-1), max_ms, tail (final exp decay ms), crest (max crest dB
      before the automatic soft-clip stops), tail (exp decay ms over the last 70 %; default max_ms / 4), limit (use the limiter: noise-like sounds)."""


def L(src, gain_db=0.0, at=0.0, role="attack", **ops):
    return dict(src=src, gain_db=gain_db, at=at, role=role, **ops)


def A(src, g=0.0, at=0.0, **o):  # attack: dry, full band; a light per-layer tanh takes ~2.5 dB off a lone spike
    o.setdefault("drive", 1.0)
    return L(src, g, at, "attack", **o)


def B(src, g=-3.0, at=16.0, **o):  # body: HP 110, light drive, LP sweep
    o.setdefault("hp", 110)
    o.setdefault("drive", 1.6)
    o.setdefault("sweep", (5000, 900, 35))
    o.setdefault("tau", 70)
    return L(src, g, at, "body", **o)


def T(src, g=-10.0, at=0.0, **o):  # texture: cloth, net, scuff
    return L(src, g, at, "tex", **o)


def ball(f, g=-6.0, at=2.0, tau=26.0, **p):
    p.setdefault("hard", 2.5)
    return L("syn:ball", g, at, "syn", p=dict(f=f, tau=tau, **p))


POST = dict(hp=75, shape=1.5, eq=[], room=0.25, max_ms=330, crest=13.0)


def post(**kw):
    d = dict(POST)
    d.update(kw)
    return d


EVENTS = {}


def ev(name, folder, kind, tier, when, config, takes, profile="oneshot", **pk):
    EVENTS[name] = dict(folder=folder, kind=kind, tier=tier, profile=profile, when=when, config=config, takes=takes, post=post(**pk))


# ------------------------------------------------------------------------------------------------ receive (forearms)
ev("receive_soft", "receive", "Receive", "soft", "incoming < 50 studs/s", "Vol 0.45",
   [[A("k_grass2"), B("k_snow0", -3, 13, drive=0.8), ball(185, -7, tau=22)],
    [A("k_carpet1"), B("k_step7", -3, 10, drive=0.8), ball(178, -7, tau=24)],
    [A("k_grass1"), B("k_snow3", -3, 14, drive=0.8), ball(192, -7, tau=22)],
    [A("k_carpet0"), B("k_step1", -3, 10, drive=0.8), ball(182, -7, tau=23)]],
   shape=2.0, max_ms=260, room=0.12)
ev("receive_firm", "receive", "Receive", "firm", "incoming 50-90 studs/s", "Vol 0.6",
   [[A("f_land1"), A("k_grass2", -5), B("k_snow1", -2, 14), ball(172, -6, tau=27)],
    [A("k_step7"), A("f_land1", -4, st=2), B("k_snow2", -2, 15), ball(168, -6, tau=28)],
    [A("f_land1b", st=1), A("k_carpet0", -5), B("k_step8", -2, 14), ball(175, -6, tau=27)],
    [A("f_land1", st=1), A("f_fall3", -5), B("k_snow1", -2, 16, st=1), ball(170, -6, tau=28)]],
   max_ms=300)
ev("receive_hard", "receive", "Receive", "hard", "incoming >= 90 studs/s", "Vol 0.8",
   [[A("f_land1"), A("f_flesh3", -7, hs=(5000, -4)), B("k_punchm1", -1, 16, drive=2.0), ball(158, -5, tau=32)],
    [A("f_fall3"), A("f_flesh3", -7, st=-1, hs=(5000, -4)), B("k_punchm3", -1, 17, drive=2.0), ball(152, -5, tau=33)],
    [A("f_land1b"), A("f_flesh1", -7, hs=(5000, -4)), B("k_snow1", -1, 16, drive=2.0, st=-2), ball(155, -5, tau=34)],
    [A("k_step8"), A("f_flesh3", -6, st=1, hs=(5000, -4)), B("k_punchm1", -1, 18, st=-1, drive=2.0), ball(160, -5, tau=32)]],
   shape=3.5, max_ms=340, room=0.22)
# ------------------------------------------------------------------------------------------------ dig (kick-style)
ev("dig", "dig", "Dig", "", "a dive / hard-incoming dig", "Vol 0.75",
   [[A("f_land1", st=-2), A("k_snow1", -3), B("f_stage1", -1, 18, st=-3, drive=2.2, sweep=(4000, 700, 40)), ball(140, -6, tau=36), T("k_cloth2", -9, 30)],
    [A("k_step7", st=-2), A("k_snow2", -3), B("f_stage1", -1, 20, st=-2, drive=2.2, sweep=(4000, 700, 40)), ball(136, -6, tau=38), T("f_rustle1", -10, 28)],
    [A("f_fall3", st=-1), A("k_snow0", -3), B("k_punchm3", -1, 18, st=-2, drive=2.2), ball(142, -6, tau=36), T("k_cloth2", -9, 34, st=2)],
    [A("f_land1b", st=-2), A("k_grass2", -4), B("f_stage1", -1, 19, st=-4, drive=2.2, sweep=(4000, 700, 40)), ball(138, -6, tau=38), T("k_cloth4", -9, 26)]],
   shape=3.0, max_ms=380, room=0.25)
# ------------------------------------------------------------------------------------------------ set (fingertips)
ev("set_clean", "set", "Set", "clean", "every set / feint", "Vol 0.45",
   [[A("f_land7", tau=40), L("k_leather1", -4, 22, "body", hp=200), ball(300, -3, tau=32, hard=1.0)],
    [A("f_land7", st=2, tau=40), L("k_leather1", -3, 24, "body", hp=200, st=1), ball(310, -3, tau=31, hard=1.0)],
    [A("f_land7", st=-1, tau=40), L("k_grass1", -5, 23, "body", hp=250), ball(295, -3, tau=32, hard=1.0)],
    [A("k_step7", hp=250, tau=30), L("f_land7", -6, 21, "body", tau=30), ball(305, -3, tau=31, hard=1.0)],
    [A("f_land7", st=1, tau=38), L("k_leather1", -4, 25, "body", hp=200, st=1), ball(315, -3, tau=31, hard=1.0)],
    [A("k_step7", hp=250, st=2, tau=30), L("k_carpet1", -5, 22, "body", hp=250), ball(298, -3, tau=32, hard=1.0)]],
   shape=1.0, max_ms=240, room=0.35, hp=140, crest=13)
ev("set_perfect", "set", "Set", "perfect", "a perfect-timed set", "Vol 0.5",
   [[A("f_land7", 0, st=2, tau=36), ball(345, -1, tau=40, hard=0.8, drop=0.1), L("k_tick1", -14, 1, "tex")],
    [A("f_land7", 0, st=3, tau=36), ball(352, -1, tau=42, hard=0.8, drop=0.1), L("k_tick1", -15, 1, "tex", st=-2)]],
   shape=1.0, max_ms=260, room=0.35, hp=160, crest=13)
# ------------------------------------------------------------------------------------------------ spike
_HS = dict(hs=(5000, -4), drive=1.5, tau=70)  # the smack: high shelf -4 dB, its hiss tail shortened
ev("spike_light", "spike", "Spike", "light", "spike contact, p < 0.7", "Vol 0.6 + 0.4p",
   [[A("f_smack", **_HS), A("f_land1", -5), B("k_punchm1", -3, 12), ball(215, -6, tau=24)],
    [A("f_smack", st=-1, **_HS), A("k_step7", -5), B("k_snow1", -3, 13), ball(210, -6, tau=25)],
    [A("f_flesh3", **_HS), A("f_land1", -4), B("k_punchm3", -3, 12), ball(220, -6, tau=24)],
    [A("f_smack", st=1, **_HS), A("f_land1", -5, st=-1), B("k_snow2", -3, 14), ball(212, -6, tau=25)],
    [A("f_flesh3", st=-1, **_HS), A("k_grass2", -5), B("k_punchm1", -3, 13, st=1), ball(208, -6, tau=26)],
    [A("f_smack", st=-2, **_HS), A("f_flesh1", -5), B("k_step8", -3, 12), ball(218, -6, tau=24)]],
   shape=3.5, max_ms=300, room=0.2)
ev("spike_heavy", "spike", "Spike", "heavy", "spike contact, p >= 0.7", "Vol 0.6 + 0.4p",
   [[A("f_smack", st=-2, tau=90), A("f_flesh2", -4, tau=90), B("k_punchm2", -1.5, 20, drive=2.4), B("k_snow2", -5, 24, st=-2), ball(182, -5, tau=34)],
    [A("f_flesh2", st=-1, tau=90), A("f_smack", -3, st=-3, tau=90), B("k_punchm4", -1.5, 20, drive=2.4), B("k_snow1", -5, 23, st=-2), ball(176, -5, tau=36)],
    [A("f_smack", st=-3, tau=90), A("f_flesh3", -4, tau=90), B("k_punchm2", -1.5, 22, st=-1, drive=2.4), B("k_step8", -5, 22, st=-3), ball(180, -5, tau=35)],
    [A("f_flesh2", st=-2, tau=90), A("f_land1", -4), B("k_punchm0", -1.5, 20, drive=2.4), B("k_snow2", -5, 24, st=-3), ball(172, -5, tau=37)],
    [A("f_smack", st=-2, tau=90), A("f_flesh1", -4, tau=90), B("k_punchm4", -1.5, 21, st=1, drive=2.4), B("k_snow1", -5, 25, st=-3), ball(178, -5, tau=35)],
    [A("f_flesh2", tau=90), A("f_smack", -2, st=-4, tau=90), B("k_punchm2", -1.5, 19, st=-2, drive=2.4), B("k_step8", -5, 22, st=-2), ball(170, -5, tau=38)]],
   shape=4.0, max_ms=400, room=0.3, eq=[(260, 2.0, 1.0)])
ev("spike_sub", "spike", "Spike layer", "sub", "the hitter's OWN spike at p >= 0.7, non-positional", "Vol 0.5",
   [[L("syn:sub", 0, 0, "syn", p=dict(f0=92, f1=52, tau=80))], [L("syn:sub", 0, 0, "syn", p=dict(f0=86, f1=49, tau=88))]],
   shape=0, hp=38, room=0, max_ms=560, crest=20, jitter=False)
# ------------------------------------------------------------------------------------------------ block
ev("block_touch", "block", "Block", "touch", "a block touch that is not a stuff", "Vol 0.6",
   [[A("f_land7b", st=-2), A("f_land1", -3, at=28), B("k_snow0", -5, 14), ball(232, -8, tau=20)],
    [A("f_land1", st=2), A("k_grass1", -2, at=31), B("k_step7", -5, 13), ball(238, -8, tau=20)],
    [A("f_land7b", st=-3), A("f_land1b", -3, at=26, st=3), B("k_snow3", -5, 15), ball(228, -8, tau=21)],
    [A("f_land1b", st=3), A("k_grass2", -2, at=33), B("k_snow0", -5, 13, st=-1), ball(235, -8, tau=20)]],
   max_ms=280)
ev("block_stuff", "block", "Block", "stuff", "a stuff block (also NetRattle x 0.4 + CrowdRoar x 0.5)", "Vol 0.85",
   [[A("f_smack", st=-2, **_HS), A("f_land1", -2, at=26), B("k_punchh2", -1, 18, drive=2.5), ball(165, -5, tau=34), T("k_cloth3", -6, 40, hp=180)],
    [A("f_flesh3", st=-1, **_HS), A("k_grass2", -2, at=28), B("k_punchh3", -1, 18, drive=2.5), ball(160, -5, tau=35), T("k_cloth3", -6, 44, st=1, hp=180)],
    [A("f_smack", st=-3, **_HS), A("f_land1", -2, at=24, st=-1), B("k_punchh1", -1, 20, drive=2.5), ball(162, -5, tau=35), T("k_cloth1", -6, 38, hp=180)],
    [A("f_flesh2", st=-2, tau=45), A("k_step7", -2, at=27), B("k_punchh2", -1, 19, st=1, drive=2.5), ball(168, -5, tau=33), T("k_cloth3", -6, 42, st=-1, hp=180)]],
   shape=4.0, max_ms=420, room=0.3, eq=[(250, 2.0, 1.0)])
# ------------------------------------------------------------------------------------------------ serve
ev("serve_float", "serve", "Serve", "float", "float serve contact", "Vol 0.7",
   [[A("f_land1"), A("f_smack", -8, **_HS), B("k_punchm1", -4, 12, tau=40), ball(205, -5, tau=24)],
    [A("f_land1", st=1), A("f_flesh3", -8, **_HS), B("k_snow1", -4, 13, tau=40), ball(200, -5, tau=25)],
    [A("f_land1", st=2), A("f_smack", -7, st=-1, **_HS), B("k_step7", -4, 12, tau=40), ball(208, -5, tau=24)],
    [A("f_land1b", st=2), A("f_smack", -8, st=1, **_HS), B("k_step8", -4, 14, tau=40), ball(203, -5, tau=25)]],
   max_ms=280)
ev("serve_jump", "serve", "Serve", "jump", "jump serve contact (first batch: SpikeLight x 0.8 instead)", "Vol 0.8",
   [[A("f_flesh1", st=-2, **_HS), A("f_land1", -2, st=-3), B("k_punchm0", -2, 17, tau=95), ball(186, -4, tau=34)],
    [A("f_flesh3", st=-4, **_HS), A("f_fall3", -3, st=-1), B("k_punchm3", -2, 18, st=-1, tau=95), ball(182, -4, tau=35)],
    [A("f_flesh1", st=-3, **_HS), A("f_smack", -4, st=-5, **_HS), B("k_step8", -2, 17, st=-2, tau=95), ball(188, -4, tau=34)],
    [A("f_flesh3", st=-5, **_HS), A("k_step7", -2, st=-2), B("k_punchm1", -2, 18, st=-2, tau=95), ball(180, -4, tau=35)]],
   shape=3.0, max_ms=370, room=0.45)
# ------------------------------------------------------------------------------------------------ floor, body, net
ev("bounce", "bounce", "Bounce", "", "the ball hits the floor", "Bounce speed scaling, MaxVolume 0.7",
   [[A("k_step7", tau=30), A("k_carpet1", -4), ball(250, -4, tau=46, drop=0.35), B("k_plank0", 0, 4, st=7, hp=140, tau=90)],
    [A("k_step0", tau=30), A("k_grass2", -4), ball(242, -4, tau=48, drop=0.35), B("k_plank2", 0, 4, st=7, hp=140, tau=90)],
    [A("k_snow0", tau=30), A("k_carpet0", -4), ball(256, -4, tau=45, drop=0.35), B("k_plank3", 0, 5, st=8, hp=140, tau=90)],
    [A("k_step1", tau=28), A("k_carpet1", -4, st=1), ball(246, -4, tau=47, drop=0.35), B("k_plank1", 0, 4, st=9, hp=140, tau=90)],
    [A("k_step7", st=1, tau=30), A("k_grass1", -4), ball(238, -4, tau=48, drop=0.35), B("k_plank2", 0, 5, st=8, hp=140, tau=90)],
    [A("k_step0", st=-1, tau=30), A("k_carpet0", -4, st=1), ball(252, -4, tau=46, drop=0.35), B("k_plank0", 0, 4, st=6, hp=140, tau=90)]],
   max_ms=420, room=0.6, tail=130)
ev("dive_land", "dive", "Dive", "land", "dive / pancake landing frame", "Vol 0.5",
   [[A("f_fall1"), B("k_dropleather", -1, 6, drive=1.8, tau=90), T("f_rustle1", -4, 20), T("f_slide1", -6, 30, hp=150)],
    [A("f_fall2"), B("f_slide1", -1, 8, drive=1.8, tau=90), T("k_cloth2", -4, 24), T("f_rustle2", -6, 60)],
    [A("f_fall3"), B("k_dropleather", -1, 8, st=-2, drive=1.8, tau=90), T("f_rustle5", -4, 18), T("k_cloth4", -6, 70)],
    [A("f_fall1", st=-1), B("f_slide1", -1, 6, st=1, drive=1.8, tau=90), T("f_rustle1", -4, 26, st=2), T("k_cloth2", -6, 80)]],
   shape=2.5, max_ms=420, room=0.2, hp=90, crest=15)
ev("net_rattle", "net", "Net", "", "the ball goes into the net; also under a stuff", "Vol 0.5",
   [[T("k_cloth3", 0, 0, hp=180), T("f_rustle5", -3, 18, hp=250), A("k_snow4", -7, hp=120), T("k_cloth4", -5, 70)],
    [T("k_cloth4", 0, 0), T("k_cloth3", -3, 22, hp=180, st=2), A("k_snow3", -7, hp=120), T("f_rustle5", -5, 60, hp=250)],
    [T("f_rustle5", 0, 0, hp=250), T("k_cloth3", -3, 16, hp=180), A("k_grass0", -7, hp=120), T("k_cloth1", -5, 80, hp=200)],
    [T("k_cloth3", 0, 0, hp=180, st=3), T("k_cloth4", -3, 26), A("k_snow4", -7, hp=120, st=2), T("f_rustle2", -5, 50, hp=250)]],
   shape=2.0, max_ms=420, room=0.2, hp=150, crest=16)
ev("tape_ping", "net", "Net", "tape", "the ball clips the net tape / an antenna", "Vol 0.5, PlaybackSpeed 0.8-1.3 with speed",
   [[A("k_plank4", 0, st=9, hp=200), A("k_belt1", -6), L("syn:ping", 3, 1, "syn", p=dict(f=640, tau=70))],
    [A("k_plank4", 0, st=11, hp=200), A("k_belt1", -6, st=-2), L("syn:ping", 3, 1, "syn", p=dict(f=690, tau=65))],
    [A("k_plank0", 0, st=8, hp=200), A("k_belt2", -6), L("syn:ping", 2, 1, "syn", p=dict(f=610, tau=75))]],
   shape=3.0, max_ms=360, room=0.2, hp=200, crest=17)
ev("let_cord", "net", "Net", "let cord", "a serve that clips the tape (with TapePing)", "Vol 0.6",
   [[A("k_plank4", -1, st=7, hp=180), T("k_cloth2", 0, 8), T("k_cloth3", -4, 50, hp=180), A("k_belt1", -9)],
    [A("k_plank0", -1, st=7, hp=180), T("k_cloth4", 0, 6), T("k_cloth2", -4, 55), A("k_belt2", -9)]],
   shape=2.5, max_ms=400, room=0.2, hp=160, crest=16)
# ------------------------------------------------------------------------------------------------ whooshes
ev("windup", "whoosh", "Spike wind-up", "", "charge start; the peak (~360 ms in) is the release", "Vol 0.1-0.35, PlaybackSpeed 0.9-1.2",
   [[L("syn:rise", -2, 0, "syn", p=dict(dur=370, lo=250, hi=2400, seed=7)), L("f_swooshlight", 0, 0, "whoosh", st=-5, hp=250, peak_at=360, stop_after=60),
     L("f_swoosh1", -4, 0, "whoosh", st=-3, peak_at=360, stop_after=60)],
    [L("syn:rise", -2, 0, "syn", p=dict(dur=370, lo=220, hi=2100, seed=11)), L("f_swooshlight", 0, 0, "whoosh", st=-7, hp=250, peak_at=360, stop_after=60),
     L("f_swoosh2", -4, 0, "whoosh", st=-4, hp=200, peak_at=360, stop_after=60)]],
   profile="whoosh", shape=0, room=0.1, max_ms=440, hp=180, jitter=False, crest=30, tail=400)
ev("passby", "whoosh", "Pass-by", "", "an incoming spike within 6 studs (opponent only); the peak is ~90 ms in", "Vol 0.5, start 0.09 s early",
   [[L("f_swoosh3", 0, 0, "whoosh", st=3, peak_at=90), L("f_swish", -8, 0, "whoosh", peak_at=90)],
    [L("f_whoosh03", 0, 0, "whoosh", st=7, peak_at=90), L("f_swoosh4", -4, 0, "whoosh", st=4, peak_at=90)],
    [L("f_whoosh03", 0, 0, "whoosh", st=4, peak_at=90), L("f_swish", -9, 0, "whoosh", st=-2, peak_at=90)],
    [L("f_swish", 0, 0, "whoosh", st=-3, peak_at=90), L("f_swoosh3", -5, 0, "whoosh", st=5, peak_at=90)]],
   profile="whoosh", shape=0, room=0.1, max_ms=300, hp=250, jitter=False, crest=30, tail=60)
# ------------------------------------------------------------------------------------------------ UI
ev("ui_tick", "ui", "UI", "tick", "hover / step", "UI Vol 0.5", [[A("k_tick1", 0, st=-4), A("k_uiclick3", -3, st=-2)]],
   profile="ui", shape=0, room=0, hp=300, max_ms=80, jitter=False, crest=30)
ev("ui_confirm", "ui", "UI", "confirm", "confirm / ready", "UI Vol 0.5",
   [[A("k_select2", 0), A("k_select2", -2, at=70, st=5), A("k_tick1", -12)]],
   profile="ui", shape=0, room=0.08, hp=250, max_ms=260, jitter=False, crest=30)
ev("ui_error", "ui", "UI", "error", "a rejected action", "UI Vol 0.5", [[A("k_error4", 0, st=-3)]],
   profile="ui", shape=0, room=0.05, hp=200, max_ms=300, jitter=False, crest=30)

# synth-only events: (generator, kwargs, seed)
SYNTH = {
    "whistle_short": dict(folder="whistle", kind="Whistle", tier="short", profile="whoosh", when="serve", config="Vol 0.5, non-positional",
                          gen="whistle", args=dict(pattern="short"), seeds=[24500]),
    "whistle_long": dict(folder="whistle", kind="Whistle", tier="long", profile="whoosh", when="rally end", config="Vol 0.5",
                         gen="whistle", args=dict(pattern="long"), seeds=[24510]),
    "whistle_double": dict(folder="whistle", kind="Whistle", tier="double", profile="whoosh", when="fault", config="Vol 0.5",
                           gen="whistle", args=dict(pattern="double"), seeds=[24520]),
    "crowd_bed": dict(folder="crowd", kind="Crowd bed", tier="", profile="loop", when="always on in matches (12 s loop)",
                      config="Crowd group, RallyAudio bed gain", gen="crowd", args=dict(kind="bed", dur=12.0), seeds=[24600]),
    "crowd_swell": dict(folder="crowd", kind="Crowd swell", tier="", profile="whoosh", when="a kill / a long rally", config="Crowd Vol 0.5",
                        gen="crowd", args=dict(kind="swell", dur=4.0), seeds=[24700, 24701]),
    "crowd_roar": dict(folder="crowd", kind="Crowd roar", tier="", profile="whoosh", when="a stuff block", config="Crowd Vol 0.5",
                       gen="crowd", args=dict(kind="roar", dur=2.6), seeds=[24800, 24801]),
    "crowd_ohh": dict(folder="crowd", kind="Crowd ohh", tier="", profile="whoosh", when="a dead ball within 1 stud out", config="Crowd Vol 0.5",
                      gen="crowd", args=dict(kind="ohh", dur=1.7), seeds=[25200, 25201]),
}


def used_sources():
    return {l["src"] for e in EVENTS.values() for take in e["takes"] for l in take if not l["src"].startswith("syn:")}
