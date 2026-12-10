#!/usr/bin/env python3
"""Static metadata checks for force-app (no org needed).

Each check asserts the intended state of one open issue, read from XML only.
A check fails until its issue is fixed. Known-red checks are listed in
expected_failures.txt; the run fails if

  * a check fails that is NOT listed (a regression or a new problem), or
  * a check is listed but now passes (delete it from the list).

So the list can only shrink. Everything here is read from metadata, not
verified in an org.

Usage: python3 scripts/static_checks/check_metadata.py [--root force-app/main/default]
"""
import argparse
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

NS = "{http://soap.sforce.com/2006/04/metadata}"
HERE = Path(__file__).resolve().parent
CHECKS = []


def check(cid, issue, title):
    def wrap(fn):
        CHECKS.append((cid, issue, title, fn))
        return fn
    return wrap


class Meta:
    def __init__(self, root):
        self.root = Path(root)
        self.flows = {p.name[: -len(".flow-meta.xml")]: p
                      for p in sorted((self.root / "flows").glob("*.flow-meta.xml"))}
        self.events = sorted(p.parent.name for p in
                             (self.root / "objects").glob("*__e/*.object-meta.xml"))
        self.classes = sorted(p.name[: -len(".cls")] for p in (self.root / "classes").glob("*.cls"))

    def xml(self, path):
        return ET.parse(path).getroot()

    def flow_status(self, name):
        el = self.xml(self.flows[name]).find(NS + "status")
        return el.text if el is not None else None

    def record_creates(self, name):
        for rc in self.xml(self.flows[name]).findall(NS + "recordCreates"):
            yield (rc.findtext(NS + "name"), rc.findtext(NS + "object"),
                   rc.find(NS + "faultConnector") is not None)


@check("C230", "#230", "Opportunity_Line_Item_After_Membership is inactive or absent")
def c230(m):
    n = "Opportunity_Line_Item_After_Membership"
    if n in m.flows and m.flow_status(n) == "Active":
        return [f"{n} is Active"]
    return []


@check("C279", "#279", "DPEV_Listener_Membership_Finder creates no BPEV_* events")
def c279(m):
    n = "DPEV_Listener_Membership_Finder"
    if n not in m.flows:
        return []
    return [f"{n}: {el} creates {obj}" for el, obj, _ in m.record_creates(n)
            if obj and obj.startswith("BPEV_")]


@check("C280", "#280", "MFS Status__c picklist contains 'Import Incomplete'")
def c280(m):
    f = m.root / "objects/Membership_Form_Submission__c/fields/Status__c.field-meta.xml"
    return [] if "Import Incomplete" in f.read_text() else ["value missing"]


@check("C282", "#282", "Test classes use the _TEST suffix")
def c282(m):
    return [f"{c} uses _Test" for c in m.classes if c.endswith("_Test")]


@check("C294", "#294", "Every platform-event publish has a fault connector")
def c294(m):
    return [f"{fl}: {el} ({obj}) has no fault connector"
            for fl in m.flows for el, obj, has_fault in m.record_creates(fl)
            if obj and obj.endswith("__e") and not has_fault]


@check("C295", "#295", "Create_Opportunity_Create_DPEV_Flow no longer exists")
def c295(m):
    return ["flow still exists"] if "Create_Opportunity_Create_DPEV_Flow" in m.flows else []


@check("C296", "#296", "Create_Membership_DPEV__e no longer exists")
def c296(m):
    return ["event still exists"] if "Create_Membership_DPEV__e" in m.events else []


@check("C297", "#297", "Member_test_autolaunched and MFS_Force_PE_Testing no longer exist")
def c297(m):
    return [f"{n} still exists" for n in ("Member_test_autolaunched", "MFS_Force_PE_Testing")
            if n in m.flows]


@check("C298", "#298", "Every event has a listener named per rule N2")
def c298(m):
    out = []
    for ev in m.events:
        mt = re.match(r"(BPEV|DPEV)_(.+)__e$", ev)
        if mt and f"{mt[1]}_Listener_{mt[2]}" not in m.flows:
            out.append(f"{ev}: expected flow {mt[1]}_Listener_{mt[2]}")
    return out


@check("C299", "#299", "Record-triggered flows are named per rule N3 (RTF_<Object>_<Before|After>_<Purpose>)")
def c299(m):
    out = []
    for name, path in m.flows.items():
        start = m.xml(path).find(NS + "start")
        trig = start.findtext(NS + "triggerType") if start is not None else None
        if trig in ("RecordAfterSave", "RecordBeforeSave", "RecordBeforeDelete") \
                and not re.match(r"RTF_[A-Za-z0-9_]+_(Before|After)_[A-Za-z0-9_]+$", name):
            out.append(f"{name} ({trig})")
    return out


@check("C088", "#88", "Every custom object and custom field has a description")
def c088(m):
    out = []
    for p in sorted((m.root / "objects").rglob("*-meta.xml")):
        if not (p.name.endswith(".object-meta.xml") or p.name.endswith(".field-meta.xml")):
            continue
        obj = p.parent.name if p.name.endswith(".object-meta.xml") else p.parent.parent.name
        if not (obj.endswith("__c") or obj.endswith("__e") or obj.endswith("__mdt")):
            continue  # standard object; standard fields are not ours to describe
        if p.name.endswith(".field-meta.xml") and not p.stem.replace(".field-meta", "").endswith("__c"):
            continue
        d = m.xml(p).findtext(NS + "description")
        if not (d and d.strip()):
            out.append(str(p.relative_to(m.root)))
    return out


def load_expected(path):
    if not path.exists():
        return set()
    return {ln.split("#")[0].strip() for ln in path.read_text().splitlines()
            if ln.split("#")[0].strip()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="force-app/main/default")
    ap.add_argument("--expected", default=str(HERE / "expected_failures.txt"))
    ap.add_argument("-v", "--verbose", action="store_true", help="list every violation")
    a = ap.parse_args()
    m = Meta(a.root)
    expected = load_expected(Path(a.expected))
    bad = False
    for cid, issue, title, fn in CHECKS:
        v = fn(m)
        known = cid in expected
        if v and known:
            state = "EXPECTED-FAIL"
        elif v:
            state, bad = "FAIL", True
        elif known:
            state, bad = "FIXED (remove from expected_failures.txt)", True
        else:
            state = "pass"
        print(f"{cid} {issue:<5} {state:<14} {title}" + (f"  [{len(v)}]" if v else ""))
        if v and (a.verbose or state == "FAIL"):
            for line in v:
                print(f"      - {line}")
    unknown = expected - {c[0] for c in CHECKS}
    if unknown:
        print(f"expected_failures.txt names unknown checks: {sorted(unknown)}")
        bad = True
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
