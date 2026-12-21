# SPDX-License-Identifier: MPL-2.0

"""Generate small deterministic, fictional XPENG-like ZIPs. Never reads user data."""
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo
import sys

folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent / "Examples"
folder.mkdir(exist_ok=True, parents=True)
# 23:58 UTC, deliberately spanning an internal UTC day boundary.
start = 1796083200 - 120
headers = {
    "operation": "vin,timer,cdcu_totalodometer,esp_vehspd,ldcu_currentgearlev",
    "power_energy": "vin,timer,ldcu_chrgpwr,ldcu_bms_soc_disp,bms_battvolt,bms_battcurr,ldcu_dstbatdisp_dynamic,bms_batttempmax_gb",
    "status": "vin,timer,ldcu_tpmsprfl,ldcu_tpmsprfr,ldcu_tpmsprrl,ldcu_tpmsprrr",
}

def create(name, times, vin="TEST-TRAJECTOIRE-A", tyres=True, offset=0, method=ZIP_DEFLATED, conflict=False):
    records = {key: [header] for key, header in headers.items()}
    for i in times:
        drive = i <= 240
        charge = i >= 300
        key = f"{vin},{start+offset+i}"
        km = 100 + min(i, 240) // 60 + (10 if conflict else 0)
        records["operation"].append(f"{key},{km},{60 if drive else 0},{1 if drive else 4}")
        records["power_energy"].append(f"{key},{9 if charge else 0},{50 + int(i>=570)},600,{30 if drive else (-15 if charge else 0)},240,22")
        records["status"].append(f"{key},240,245,250,255")
    with ZipFile(folder / (name + ".zip"), "w") as archive:
        for key, rows in records.items():
            if not tyres and key == "status":
                continue
            entry = ZipInfo("TEST_driving_" + key + "_di.csv")
            archive.writestr(entry, ("\ufeff" + "\r\n\r\n".join(rows)).encode(), compress_type=method)

create("01-start", [*range(451), 60, 61], tyres=False)
create("02-continuation", range(120, 901))
create("03-complete", range(901))
create("04-reversed", reversed(range(901)), method=ZIP_STORED)
create("05-other-vehicle", range(901), vin="TEST-TRAJECTOIRE-B")
create("06-next-year", range(901), offset=370*86400)
create("07-conflict", range(901), conflict=True)
(folder / "08-invalid.zip").write_bytes(b"invalid fixture")

# All three cars share the same timestamps. C has a distinctive odometer,
# speed and consumption. Test both row-interleaved and folder-based exports.
def rows_for(name, category):
    with ZipFile(folder / (name + ".zip")) as archive:
        text = archive.read("TEST_driving_" + category + "_di.csv").decode("utf-8-sig")
        return [line for line in text.splitlines()[1:] if line]

def write_rows(archive, path, category, rows):
    entry = ZipInfo(path + "TEST_driving_" + category + "_di.csv")
    archive.writestr(entry, ("\ufeff" + "\r\n".join([headers[category]] + rows)).encode(), compress_type=ZIP_DEFLATED)

with ZipFile(folder / "09-third-vehicle.zip", "w") as third, \
     ZipFile(folder / "10-three-vehicles.zip", "w") as mixed, \
     ZipFile(folder / "11-subfolders.zip", "w") as split:
    for category in headers:
        a = rows_for("03-complete", category)
        b = rows_for("05-other-vehicle", category)
        c = []
        for i, row in enumerate(a):
            fields = row.split(",")
            fields[0] = "TEST-TRAJECTOIRE-C"
            if category == "operation":
                fields[2] = str(32000 + min(i, 240) // 40)
                fields[3] = "90" if i <= 240 else "0"
            if category == "power_energy" and i <= 240:
                fields[5] = "35"
            c.append(",".join(fields))
        write_rows(third, "", category, c)
        write_rows(mixed, "", category, [row for triple in zip(a, b, c) for row in triple])
        for path, rows in zip(["A/", "B/", "C/"], [a, b, c]):
            write_rows(split, path, category, rows)

# Two partial calendar months, repeatable trips and charges.
from datetime import datetime, timezone
base = int(datetime(2026, 11, 4, 11, tzinfo=timezone.utc).timestamp())
records = {key: [] for key in headers}
def taper(session, samples=481):
    # Each charge holds a plateau, then tapers towards 80 %. The knee and the final
    # power differ per session, so the curves can be told apart. The trapezoidal
    # energy stays at exactly 16 kWh (an average of 24 kW over 40 minutes).
    knee = 0.2 + 0.05 * (session % 7)
    final = 0.4 + 0.08 * (session % 5)
    shape = [1 if i / (samples - 1) < knee else
             1 - (1 - final) * (i / (samples - 1) - knee) / (1 - knee) for i in range(samples)]
    area = sum(shape) - (shape[0] + shape[-1]) / 2
    return [value * 24 * (samples - 1) / area for value in shape]

def road_trip(day, mileage):
    # A 140 km motorway drive, 70 km at 100 km/h (23 kWh/100 km) then 70 km at
    # 120 km/h (28 kWh/100 km), from 80 % down to about 20 %, followed by a DC fast
    # charge back to 80 % that holds 120 kW up to 50 % and tapers to 40 kW. The
    # battery holds 0.6 kWh per percentage point, like the other trips.
    # Returns the odometer at the end of the drive.
    tick = base + day * 86400 - 7200
    level, km = 80.0, 0.0
    def row(speed, gear, charge, current):
        records["operation"].append(f"TEST-TRAJECTOIRE-D,{tick},{mileage + int(round(km, 6))},{speed},{gear}")
        records["power_energy"].append(f"TEST-TRAJECTOIRE-D,{tick},{charge},{int(level)},400,{current},{int(level)*4},25")
        records["status"].append(f"TEST-TRAJECTOIRE-D,{tick},240,245,250,255")
    row(100, 1, 0, 57.5)
    for speed, current, steps in [(100, 57.5, 504), (120, 84, 420)]:
        for _ in range(steps):
            tick += 5
            km += speed * 5 / 3600
            level -= current * 400 / 1000 * 5 / 3600 / 0.6
            row(speed, 1, 0, current)
    tick += 5
    row(0, 4, 0, 0)
    tick += 300
    while True:
        kW = 120 if level < 50 else 120 - 80 * (min(level, 80) - 50) / 30
        row(0, 4, round(kW, 4), round(-kW * 1000 / 400, 1))
        if level >= 80:
            break
        tick += 5
        level += kW * 5 / 3600 / 0.6
    tick += 5
    row(0, 4, 0, 0)
    return mileage + int(round(km, 6))

offset = 0
for session, day in enumerate([0, 4, 7, 11, 15, 20, 24, 27, 29, 31, 35, 38, 41]):
    if day == 4:
        offset = road_trip(1, 4260) - 4260
    mileage = 4200 + session * 60 + offset
    power = taper(session)
    for step in range(1202):
        driving = step <= 720
        tick = base + day * 86400 + (step * 5 if driving else 21600 + (step - 721) * 5)
        key = f"TEST-TRAJECTOIRE-D,{tick}"
        level = 80 - int(step / 36) if driving else 60 + int((step - 721) / 24)
        charge = 0 if driving else round(power[step - 721], 4)
        current = (34 if day < 27 else 30) if driving else round(-charge * 1000 / 400, 1)
        records["operation"].append(f"{key},{mileage + min(step,720)//12},{60 if driving else 0},{1 if driving else 4}")
        records["power_energy"].append(f"{key},{charge},{level},400,{current},{level*4},25")
        records["status"].append(f"{key},240,245,250,255")
with ZipFile(folder / "12-reports.zip", "w") as archive:
    for category, rows in records.items():
        write_rows(archive, "", category, rows)
