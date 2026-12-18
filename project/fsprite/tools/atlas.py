# atlas.py -- Forrest, from the atlas in art\forrest: python tools\atlas.py
#	art\forrest has what the author delivers: forrest-atlas.json, forrest-character.png, forrest-effects.png.
#	Nothing is changed in the pictures; the JSON becomes three files that gBASIC includes:
#	  art\clips.gbas	constants: frames, clips, effects, how long an action takes, when its events are
#	  art\frames.gbas	DATA for picture.gbas: where each frame is, the steps of each clip and effect
#	  art\tracks.gbas	DATA for world.gbas: the effects that an action starts, and when
import json, os
here = os.path.dirname(os.path.abspath(__file__)); ART = os.path.join(here, "..", "art")
TICK = 1000 / 60                                    # the world goes on by ticks of 1/60 second

def name(s): return s.upper().replace("-", "_")
def num(v): return ("%.2f" % v).rstrip("0").rstrip(".") if isinstance(v, float) else str(v)
def ticks(ms): return int(ms / TICK + 0.5)
def write(file, lines):
    open(os.path.join(ART, file), "w", newline="\r\n").write("\n".join(lines) + "\n")

def main():
    d = json.load(open(os.path.join(ART, "forrest", "forrest-atlas.json")))
    frames = list(d["frames"]); sparks = list(d["effectFrames"]); clips = list(d["clips"]); effects = list(d["effectClips"])
    head = "; %s -- made by tools\\atlas.py from art\\forrest\\forrest-atlas.json"

    # ---- constants
    C = [head % "clips.gbas", "; everything is in pixels of the atlas, x to the right and y down from the ground below the figure, facing right"]
    C.append("CONST FRAMES = %d, SPARKS = %d, CLIPS = %d, STEPS = %d, EFFECTS = %d, EFFECT_STEPS = %d" % (
        len(frames) - 1, len(sparks) - 1, len(clips) - 1, sum(len(d["clips"][c]["steps"]) for c in clips) - 1,
        len(effects) - 1, sum(len(d["effectClips"][e]["steps"]) for e in effects) - 1))
    def consts(prefix, names, per=6):
        for i in range(0, len(names), per): C.append("CONST " + ", ".join("%s%s = %d" % (prefix, name(n), names.index(n)) for n in names[i:i + per]))
    C.append("; the frames, in forrest-character.png"); consts("F_", frames)
    C.append("; the frames of effects, in forrest-effects.png"); consts("E_", sparks)
    C.append("; clips: a pose, a movement that repeats, an action that is played once"); consts("CL_", clips)
    C.append("; effects"); consts("FX_", effects)
    C.append("; how long an action takes, in ticks; when its events happen, and where")
    tracks = []
    for c in clips:
        clip = d["clips"][c]
        if clip.get("loop") or len(clip["steps"]) < 2: continue
        line = ["TICKS_%s = %d" % (name(c), ticks(sum(s["durationMs"] for s in clip["steps"])))]; at = 0
        for s in clip["steps"]:
            for e in s.get("events", []):
                line.append("AT_%s_%s = %d" % (name(c), name(e["name"]), ticks(at)))
                if "offset" in e: line += ["%s_%s_X = %s" % (name(c), name(e["name"]), num(e["offset"][0])), "%s_%s_Y = %s" % (name(c), name(e["name"]), num(e["offset"][1]))]
            at += s["durationMs"]
        for t in clip.get("effectTracks", []):
            at = "AT_%s_%s = %d" % (name(c), name(t["clip"]), ticks(t["atMs"]))
            if at not in line: line.append(at)
        C.append("CONST " + ", ".join(line))
        for t in clip.get("effectTracks", []):
            space = d["effectClips"][t["clip"]]["space"]
            tracks.append((clips.index(c), ticks(t["atMs"]), effects.index(t["clip"]), t["offset"][0], t["offset"][1], int(space == "world"), int(t["clip"] == "ground_scuff"), c, t["clip"]))
    C.append("; distance-based loops: cycle distance on the moving axis and, when present, footstep phase")
    for c in clips:
        clip = d["clips"][c]
        if not clip.get("loop") or not any("rootDelta" in s for s in clip["steps"]): continue
        deltas = [s["rootDelta"] for s in clip["steps"]]
        axes = [axis for axis in range(2) if any(delta[axis] for delta in deltas)]
        assert len(axes) == 1, (c, deltas)
        distances = [delta[axes[0]] for delta in deltas]
        total = sum(distances)
        assert total and all(distance * total > 0 for distance in distances), (c, deltas)
        line = ["%s_CYCLE = %s" % (name(c), num(round(abs(total), 2)))]
        at = 0; feet = []
        for s, distance in zip(clip["steps"], distances):
            if any(e["name"] == "footstep" for e in s.get("events", [])): feet.append(at / total)
            at += distance
        if feet:
            assert len(feet) == 2 and abs(feet[1] - feet[0] - 0.5) < 0.01, (c, feet)
            line.append("%s_FOOT = %s" % (name(c), num(round(feet[0], 4))))
        C.append("CONST " + ", ".join(line))
    C.append("CONST TRACKS = %d" % (len(tracks) - 1))
    write("clips.gbas", C)

    # ---- the tables of the picture
    F = [head % "frames.gbas", "frames_at:\t\t; x, y, width, height, pivot x, pivot y: in forrest-character.png"]
    for n in frames: f = d["frames"][n]; F.append("DATA %s\t; %s" % (", ".join(num(v) for v in f["rect"] + f["pivot"]), n))
    F.append("sparks_at:\t\t; the same in forrest-effects.png")
    for n in sparks: f = d["effectFrames"][n]; F.append("DATA %s\t; %s" % (", ".join(num(v) for v in f["rect"] + f["pivot"]), n))
    F.append("clips_at:\t\t; first step, number of steps, 1 if it repeats"); S = []
    for c in clips:
        clip = d["clips"][c]; F.append("DATA %d, %d, %d\t; %s" % (len(S), len(clip["steps"]), int(bool(clip.get("loop"))), c)); at = 0
        for s in clip["steps"]: S.append("DATA %d, %d, %d" % (frames.index(s["frame"]), at, s["durationMs"])); at += s["durationMs"]
    F.append("steps_at:\t\t; frame, from ms, for ms"); F += S
    F.append("effects_at:\t\t; first step, number of steps, motion in pixels per second: x, y"); S = []
    for e in effects:
        fx = d["effectClips"][e]; m = fx.get("motionPxPerSecond", [0, 0]); at = 0
        F.append("DATA %d, %d, %s, %s\t; %s, %s" % (len(S), len(fx["steps"]), num(m[0]), num(m[1]), e, fx["space"]))
        assert fx["blend"] == "source_over", e
        for s in fx["steps"]: S.append("DATA %d, %d, %d, %s, %s, %s" % (sparks.index(s["frame"]), at, s["durationMs"], num(s["offset"][0]), num(s["offset"][1]), num(s["opacity"]))); at += s["durationMs"]
    F.append("effect_steps_at:\t; frame, from ms, for ms, x, y, opacity"); F += S
    write("frames.gbas", F)

    # ---- the tracks of the world
    T = [head % "tracks.gbas", "tracks_at:\t\t; clip, tick, effect, x, y, 1 if it stays where it began, 1 if only on the ground"]
    T += ["DATA %d, %d, %d, %s, %s, %d, %d\t; %s: %s" % (*t[:3], num(t[3]), num(t[4]), t[5], t[6], t[7], t[8]) for t in tracks]
    write("tracks.gbas", T)
    print("%d frames, %d frames of effects, %d clips, %d effects, %d tracks" % (len(frames), len(sparks), len(clips), len(effects), len(tracks)))

if __name__ == "__main__": main()
