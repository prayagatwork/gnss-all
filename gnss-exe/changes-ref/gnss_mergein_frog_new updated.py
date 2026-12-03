#!/usr/bin/env python3
"""

gnss_mergein_frog.py  -  merge GNSS (lat / lon / alt) from a GPS TXT/CSV log into the native .frog file.

Author: Mr. Nitig Singh
contact: nitig14rdfsma@gmail.com
Dated: October 6-8, 2026
For: Coders Ready

Input file (<name>.frog)
  repeated chunks:  [uint32 name_len][name][uint32 payload_len][payload]
  chunks: meas_info, record_settings, pm_computation, calibrationfunctions,
          calibrationfunctions_refractive, then per measurement:
          geolocation (41 B), meas_data (128 B), distributions_sensorsignals (2419 B)
  geolocation payload = LabVIEW timestamp (16 B: int64 sec since 1904-01-01 UTC + uint64 fraction)
                        + latitude f64 + longitude f64 + altitude f64   (all -1.0 = "no data")
                        + 1 flag byte (left untouched)
                        
Output files (written next to the merged frog; <name> = the source frog file name without extension):
  <name>.frog       merged frog, SAME file name as the source (written to the output folder, default: a
                    "merged" sub-folder beside the source, so the original is never overwritten)
  <name>_raw.csv    merged GNSS + all frog data (details below)
  <name>_data.csv   timestamp_IST, Latitude, Longitude, Altitude + 14 instrument parameters (dCn, PM values)
  
The _raw CSV has ONE ROW PER FROG MEASUREMENT with the GNSS values AND all frog data:
  frog_* run info | meas_00..meas_27 (the 28 numbers of the meas_data block) | dist_ch000..dist_ch239
  (240-channel size histogram) | dist_tail_hex (undecoded trailer bytes, kept so nothing is lost).
Because the three values are fixed-size doubles, the merge is an in-place patch:
file size and every other byte stay identical. The original file is never modified;
output goes to the output folder (or --out).

Accepted GPS log formats (auto-detected)
  A) timestamp;latitude;longitude;altitude_m;speed_kmh;bearing_deg      (full-precision timestamps)
  B) utc_time,local_time,latitude,longitude,altitude_m,...,source        (phone logger, stamps to the MINUTE;
     ~1 row per second, so seconds are reconstructed from the row order inside each minute)

Usage ( EXE should call):
  python gnss_mergein_frog.py --gps LOG.csv --frog DATA.frog --params latitude longitude altitude --tol 60
  --tol  : match window in seconds (1, 10, 30, 60, 120, 300, 600, 1800, 3600 ...)
  
  --mode : nearest (default) = closest GPS fix inside the window
           mean            = average of all fixes in a window of width --tol centred on the frog time
           
  --params: any of timestamp latitude longitude altitude speed bearing source_mode
            (only latitude/longitude/altitude exist inside .frog; the others go to the sidecar CSV)
"""
import argparse, bisect, csv, datetime as dt, os, struct, sys

LV_EPOCH = dt.datetime(1904, 1, 1, tzinfo=dt.timezone.utc)
IST = dt.timezone(dt.timedelta(hours=5, minutes=30))
NO_DATA = -1.0
FROG_FIELDS = ("latitude", "longitude", "altitude")
ALL_PARAMS = ("timestamp", "latitude", "longitude", "altitude", "speed", "bearing", "source_mode")


# parsing the frog
def parse_chunks(buf):
    pos, out = 0, []
    while pos < len(buf):
        n = struct.unpack_from(">I", buf, pos)[0]
        name = buf[pos + 4:pos + 4 + n].decode("ascii")
        pos += 4 + n
        size = struct.unpack_from(">I", buf, pos)[0]
        pos += 4
        out.append((name, pos, size))
        pos += size
    if pos != len(buf):
        raise ValueError("Not a valid .frog file (chunk walk did not end at EOF)")
    return out


def lv_to_dt(b16):
    sec = struct.unpack(">q", b16[:8])[0]
    frac = struct.unpack(">Q", b16[8:16])[0]
    return LV_EPOCH + dt.timedelta(seconds=sec, microseconds=frac / 2**64 * 1e6)


# parsing the gps
_FMTS = ("%d-%m-%Y %H:%M:%S", "%d-%m-%Y %H:%M", "%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M")


def parse_ts(s, naive_tz):
    """ISO strings (with/without tz, 7-digit fractions) -> aware UTC datetime."""
    s = s.strip()
    try:
        t = dt.datetime.fromisoformat(s)
    except ValueError:
        head, _, rest = s.partition(".")
        digits = "".join(c for c in rest if c.isdigit())
        tail = rest[len(digits):]
        t = dt.datetime.fromisoformat(f"{head}.{digits[:6]}{tail}")
    if t.tzinfo is None:
        t = t.replace(tzinfo=naive_tz)
    return t.astimezone(dt.timezone.utc)


def _parse_stamp(s, tz):
    """'28-09-2026 04:15' style -> (aware UTC datetime, has_seconds)."""
    s = s.strip()
    for f in _FMTS:
        try:
            t = dt.datetime.strptime(s, f)
            return t.replace(tzinfo=tz).astimezone(dt.timezone.utc), ("%S" in f)
        except ValueError:
            pass
    raise ValueError(f"unrecognised timestamp: {s!r}")


def _num(r, *keys):
    for k in keys:
        v = r.get(k)
        if v is not None and str(v).strip() not in ("", "nan", "NaN", "None"):
            try:
                return float(v)
            except ValueError:
                pass
    return None


def read_gps(path, naive_tz=IST):
    """Return (rows, info). rows = time-sorted list of (utc_datetime, dict).
    Handles format A (full timestamps) and format B (minute-resolution phone log)."""
    with open(path, newline="", encoding="utf-8-sig") as f:
        lines = [ln for ln in f.read().splitlines() if ln.strip()]
    delim = max(";,\t", key=lambda c: lines[0].count(c))
    rdr = csv.DictReader(lines, delimiter=delim)
    rdr.fieldnames = [h.strip().lower() for h in rdr.fieldnames]
    raw = list(rdr)
    cols = set(rdr.fieldnames)
    base = os.path.basename(path)
    info = dict(format=None, reconstructed=False)

    def make(r, t, label, rec):
        return (t, dict(raw_timestamp=label, latitude=float(r["latitude"]), longitude=float(r["longitude"]),
                        altitude=_num(r, "altitude_m", "altitude"),
                        speed=_num(r, "speed_kmh", "speed"), bearing=_num(r, "bearing_deg", "bearing"),
                        source_mode=(r.get("source_mode") or r.get("source") or base).strip(),
                        time_reconstructed=rec))

    rows = []
    if "timestamp" in cols:                                   # ---- format A
        info["format"] = "A: full timestamps"
        for r in raw:
            try:
                t = parse_ts(r["timestamp"], naive_tz)
                rows.append(make(r, t, r["timestamp"].strip(), False))
            except (KeyError, ValueError, TypeError):
                continue
    else:                                                     # ---- format B
        tcol, tz = ("utc_time", dt.timezone.utc) if "utc_time" in cols else ("local_time", naive_tz)
        if tcol not in cols:
            raise ValueError("GPS file needs a 'timestamp', 'utc_time' or 'local_time' column")
        stamped = []
        for r in raw:
            try:
                t, has_s = _parse_stamp(r[tcol], tz)
                float(r["latitude"]); float(r["longitude"])
                stamped.append((r, t, has_s))
            except (KeyError, ValueError, TypeError):
                continue
        if stamped and all(x[2] for x in stamped):            # seconds present -> use as is
            info["format"] = "B: stamps with seconds"
            rows = [make(r, t, t.astimezone(IST).isoformat(), False) for r, t, _ in stamped]
        else:                                                 # minute resolution -> rebuild seconds
            info["format"] = "B: minute-resolution log (seconds reconstructed)"
            info["reconstructed"] = True
            runs = []                                         # consecutive rows sharing a minute stamp
            for item in stamped:
                if runs and runs[-1][0][1] == item[1]:
                    runs[-1].append(item)
                else:
                    runs.append([item])
            for k, run in enumerate(runs):
                n = len(run)
                for i, (r, t, _) in enumerate(run):
                    if k == 0 and len(runs) > 1:   off = 60 - n + i      # logging began mid-minute: rows fill the END
                    elif k == len(runs) - 1:       off = i               # logging ended mid-minute: rows fill the START
                    else:                          off = i * 60.0 / n    # drop-outs unknown: spread evenly
                    ts = t + dt.timedelta(seconds=min(off, 59.999))
                    rows.append(make(r, ts, ts.astimezone(IST).isoformat(timespec="seconds"), True))
    rows.sort(key=lambda x: x[0])
    if not rows:
        raise ValueError("No valid GPS rows (need time + latitude + longitude columns)")
    info.update(rows=len(rows), first=rows[0][0], last=rows[-1][0])
    return rows, info


def nearest(times, rows, t):
    i = bisect.bisect_left(times, t)
    cands = [j for j in (i - 1, i) if 0 <= j < len(rows)]
    j = min(cands, key=lambda k: abs((times[k] - t).total_seconds()))
    return rows[j], abs((times[j] - t).total_seconds())


CHIPS_S = (10, 30, 60, 120, 300, 600, 1800, 3600)      # the 10 sec ... 1 hr buttons


def frog_info(frog_path):
    """Quick look at a .frog: record count, time span (IST), median interval, suggested window."""
    buf = open(frog_path, "rb").read()
    ts = [lv_to_dt(buf[p:p + 16]) for n, p, s in parse_chunks(buf) if n == "geolocation"]
    dts = sorted((b - a).total_seconds() for a, b in zip(ts, ts[1:]))
    med = dts[len(dts) // 2] if dts else 0.0
    sug = next((c for c in CHIPS_S if c >= med), CHIPS_S[-1])
    return dict(records=len(ts), first=ts[0].astimezone(IST), last=ts[-1].astimezone(IST),
                interval_s=round(med, 2), suggested_tol_s=sug)


# making a ready to use data csv file from frog data -> CSV columns

# Friendly names for the 28 meas_data numbers, e.g. {"meas_01": "PM1", "meas_02": "PM2.5"}.
# The file does not store their names, so fill this in once you know them (or leave empty).
MEAS_NAMES = {}
# Parameters for the <name>_data.csv. Index = position in the 30 big-endian float32 values that follow the
# first 8 bytes of a meas_data block (same decoding as the original parse_frog_timeseries()).
DATA_PARAMS = {
    17: 'dCn_[1/cm³]', 18: 'PM2.5_classic_[µg/m³]', 19: 'PM4_classic_[µg/m³]', 20: 'PM10_classic_[µg/m³]',
    21: 'PM1_classic_[µg/m³]', 22: 'PM_thoracic_[µg/m³]', 23: 'PM_alveolic_[µg/m³]',
    24: 'PM_respirable_[µg/m³]', 25: 'PM_tot_classic_[µg/m³]', 26: 'PM2.5_ambient_[µg/m³]',
    27: 'PM4_ambient_[µg/m³]', 28: 'PM10_ambient_[µg/m³]', 29: 'PM1_ambient_[µg/m³]',
    30: 'PM_tot_ambient_[µg/m³]'}
N_MEAS, N_DIST, DIST_OFFSET = 28, 240, 394      # meas_data numbers; histogram channels; byte offset in dist block
MEAS_COLS = [f"meas_{i:02d}" for i in range(N_MEAS)]
DIST_COLS = [f"dist_ch{i:03d}" for i in range(N_DIST)]


def _lp_strings(b, minlen=2, maxn=120):
    """Find [uint32 len][printable text] strings anywhere in b (non-overlapping, in order)."""
    out, p = [], 0
    ok = lambda c: 0x20 <= c <= 0x7e or c == 0xb5
    while p + 4 < len(b):
        n = struct.unpack_from(">I", b, p)[0]
        if minlen <= n <= maxn and p + 4 + n <= len(b) and all(ok(c) for c in b[p + 4:p + 4 + n]):
            out.append(b[p + 4:p + 4 + n].decode("latin-1")); p += 4 + n
        else:
            p += 1
    return out


def frog_metadata(buf, chunks):
    """Run-level info that repeats on every CSV row."""
    c = {}
    for n, p, s in chunks:
        c.setdefault(n, (p, s))
    meta = {}
    if "meas_info" in c:
        p, s = c["meas_info"]
        b = buf[p:p + s]
        if len(b) > 17 and b[16] == 0:
            pass
        i = b.find(b"\n")                                   # date string is [len=10]DD/MM/YYYY
        if i >= 0 and i + 11 <= len(b):
            meta["frog_date"] = b[i + 1:i + 11].decode("latin-1")
    if "record_settings" in c:
        p, s = c["record_settings"]
        st = _lp_strings(buf[p:p + s])
        for k, v in zip(("frog_record_name", "frog_operator", "frog_interval_s", "frog_start_time"), st):
            meta[k] = v
    if "calibrationfunctions" in c:
        p, s = c["calibrationfunctions"]
        st = _lp_strings(buf[p:p + min(s, 400)], minlen=6)
        if st:
            meta["frog_calibration_file"] = st[0]
    return meta


def frog_records(buf, chunks):
    """One dict per measurement: meas_00.., dist_ch000.., timestamps, flag, tail hex."""
    geo = [(p, s) for n, p, s in chunks if n == "geolocation"]
    mea = [(p, s) for n, p, s in chunks if n == "meas_data"]
    dis = [(p, s) for n, p, s in chunks if n == "distributions_sensorsignals"]
    recs = []
    for i in range(len(geo)):
        r = {"geo_flag": buf[geo[i][0] + 40]}
        if i < len(mea):
            p, s = mea[i]
            r["meas_time_ist"] = lv_to_dt(buf[p:p + 16]).astimezone(IST).isoformat(timespec="milliseconds")
            for k in range(min(N_MEAS, (s - 16) // 4)):
                u = struct.unpack_from(">I", buf, p + 16 + 4 * k)[0]
                f = struct.unpack_from(">f", buf, p + 16 + 4 * k)[0]
                # a small non-zero bit pattern is an integer counter (it would be a denormal float)
                r[MEAS_COLS[k]] = u if 0 < u < 0x00800000 else float(f"{f:.7g}")
        if i < len(dis):
            p, s = dis[i]
            r["dist_time_ist"] = lv_to_dt(buf[p:p + 16]).astimezone(IST).isoformat(timespec="milliseconds")
            n = min(N_DIST, (s - DIST_OFFSET) // 8)
            for k, v in enumerate(struct.unpack_from(f">{n}d", buf, p + DIST_OFFSET)):
                r[DIST_COLS[k]] = float(f"{v:.10g}")
            r["dist_tail_hex"] = buf[p + DIST_OFFSET + 8 * N_DIST:p + s].hex()
            if i == 0:
                st = _lp_strings(buf[p + 16:p + 200], minlen=6)
                r["_dist_strings"] = st
        recs.append(r)
    return recs


# function for GNSS txt/csv and FROG file merge
def merge(gps_path, frog_path, params=("latitude", "longitude", "altitude"), tol_s=60.0,
          out_path=None, match_on="geolocation", naive_tz=IST, log_path=None, mode="nearest", data_path=None):
    params = [p.lower() for p in params]
    bad = [p for p in params if p not in ALL_PARAMS]
    if bad:
        raise ValueError(f"unknown params {bad}; choose from {ALL_PARAMS}")
    if mode not in ("nearest", "mean"):
        raise ValueError("mode must be 'nearest' or 'mean'")
    rows, ginfo = read_gps(gps_path, naive_tz)
    times = [r[0] for r in rows]

    buf = bytearray(open(frog_path, "rb").read())
    chunks = parse_chunks(buf)
    geos = [(p, s) for n, p, s in chunks if n == "geolocation"]
    meas = [(p, s) for n, p, s in chunks if n == "meas_data"]
    if len(geos) != len(meas):
        raise ValueError("geolocation / meas_data count mismatch")
    keyed = geos if match_on == "geolocation" else meas

    meta = frog_metadata(buf, chunks)
    frecs = frog_records(bytes(buf), chunks)
    if frecs and "_dist_strings" in frecs[0]:          # strings inside the distribution block
        st = frecs[0].pop("_dist_strings")
        if st:
            meta["frog_dist_cal_file"] = st[0]
        for x in st[1:]:
            if x:
                meta["frog_instrument"] = x; break
    log, matched = [], 0
    for idx, ((gp, gs), (kp, _)) in enumerate(zip(geos, keyed)):
        if gs < 41:
            raise ValueError("unexpected geolocation chunk size")
        t = lv_to_dt(bytes(buf[kp:kp + 16]))
        row, dist = nearest(times, rows, t)
        ok = dist <= tol_s
        entry = dict(index=idx, frog_time_ist=t.astimezone(IST).isoformat(timespec="milliseconds"),
                     matched=ok, gps_time=row[1]["raw_timestamp"] if ok else "", delta_s=round(dist, 3),
                     n_fixes=1 if ok else 0, time_reconstructed=row[1]["time_reconstructed"] if ok else "")
        if ok:
            matched += 1
            data = dict(row[1])
            data["timestamp"] = data["raw_timestamp"]          # GPS timestamp -> log CSV
            if mode == "mean":
                lo = bisect.bisect_left(times, t - dt.timedelta(seconds=tol_s / 2))
                hi = bisect.bisect_right(times, t + dt.timedelta(seconds=tol_s / 2))
                win = [r[1] for r in rows[lo:hi]]
                if win:
                    entry["n_fixes"] = len(win)
                    for k in FROG_FIELDS:
                        v = [w[k] for w in win if w[k] is not None]
                        if v:
                            data[k] = sum(v) / len(v)
            vals = list(struct.unpack_from(">3d", buf, gp + 16))
            for k, name in enumerate(FROG_FIELDS):
                if name in params and data[name] is not None:
                    vals[k] = data[name]
            struct.pack_into(">3d", buf, gp + 16, *vals)
            for p in params:
                if p not in FROG_FIELDS:
                    entry[p] = data[p]
            entry.update(latitude=vals[0], longitude=vals[1], altitude=vals[2])
        entry.update(meta)
        if idx < len(frecs):
            entry.update(frecs[idx])
        log.append(entry)

    if out_path is None:                                    # same file name, in a "merged" folder beside the source
        out_path = os.path.join(os.path.dirname(os.path.abspath(frog_path)), "merged", os.path.basename(frog_path))
    if os.path.abspath(out_path) == os.path.abspath(frog_path):
        raise ValueError("output would overwrite the source .frog - choose a different output folder")
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(buf)

    stem = os.path.splitext(out_path)[0]
    log_path = log_path or stem + "_raw.csv"
    data_path = data_path or stem + "_data.csv"
    extra = [p for p in ("timestamp", "speed", "bearing", "source_mode") if p in params]
    cols = (["index", "frog_time_ist", "meas_time_ist", "dist_time_ist",
             "matched", "gps_time", "delta_s", "n_fixes", "time_reconstructed",
             "latitude", "longitude", "altitude"] + extra
            + [k for k in ("frog_date", "frog_record_name", "frog_operator", "frog_interval_s", "frog_start_time",
                           "frog_instrument", "frog_calibration_file", "frog_dist_cal_file") if k in meta]
            + ["geo_flag"] + [c for c in MEAS_COLS if any(c in e for e in log)]
            + [c for c in DIST_COLS if any(c in e for e in log)] + ["dist_tail_hex"])
    head = [MEAS_NAMES.get(c, c) for c in cols]
    with open(log_path, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(head)
        for e in log:
            w.writerow([e.get(c, "") for c in cols])
    # ---- <name>_data.csv : date-time, lat, lon, alt + selected instrument parameters
    with open(data_path, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["timestamp_IST", "Latitude", "Longitude", "Altitude_[m]"] + list(DATA_PARAMS.values()))
        for idx, e in enumerate(log):
            if idx >= len(meas) or meas[idx][1] < 128:
                continue
            p = meas[idx][0]
            sec = struct.unpack_from(">Q", buf, p)[0]                      # whole seconds since 1904, as before
            ts = (LV_EPOCH + dt.timedelta(seconds=sec)).astimezone(IST).strftime("%d/%m/%Y - %H:%M:%S")
            vals = struct.unpack_from(">30f", buf, p + 8)
            w.writerow([ts, e.get("latitude", ""), e.get("longitude", ""), e.get("altitude", "")]
                       + [round(vals[k - 1], 2) for k in DATA_PARAMS])
    return dict(out=out_path, log=log_path, data=data_path, records=len(geos), matched=matched,
                unmatched=len(geos) - matched, tol_s=tol_s, mode=mode, gps_format=ginfo["format"],
                gps_span=(rows[0][0].astimezone(IST).isoformat(timespec="seconds"),
                          rows[-1][0].astimezone(IST).isoformat(timespec="seconds")))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--gps", required=True, help="GPS TXT/CSV log")
    ap.add_argument("--frog", required=True, help=".frog source data file")
    ap.add_argument("--params", nargs="+", default=["latitude", "longitude", "altitude"])
    ap.add_argument("--tol", type=float, default=60, help="match window, seconds (default 60)")
    ap.add_argument("--match-on", choices=["geolocation", "meas_data"], default="geolocation",
                    help="which frog timestamp to match (default: geolocation block timestamp)")
    ap.add_argument("--naive-tz-offset", type=float, default=5.5, help="hours, for GPS stamps lacking a tz")
    ap.add_argument("--mode", choices=["nearest", "mean"], default="nearest")
    ap.add_argument("--out", help="output .frog path (default: merged/<same name> beside the source)")
    ap.add_argument("--log", help="raw CSV path"); ap.add_argument("--data", help="data CSV path")
    a = ap.parse_args(argv)
    try:
        r = merge(a.gps, a.frog, a.params, a.tol, a.out, a.match_on,
                  dt.timezone(dt.timedelta(hours=a.naive_tz_offset)), a.log, a.mode, a.data)
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr); return 1
    print(f"Merged {r['matched']}/{r['records']} records (unmatched {r['unmatched']}, window ±{r['tol_s']:g}s)")
    print(f"GPS file : {r['gps_format']}\nGPS span : {r['gps_span'][0]} -> {r['gps_span'][1]} (IST)")
    print(f"Frog     : {r['out']}\nRaw CSV  : {r['log']}\nData CSV : {r['data']}")
    return 0 if r["unmatched"] == 0 else 2


if __name__ == "__main__":
    sys.exit(main())
