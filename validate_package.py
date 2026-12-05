"""Controlli statici della mod: non sostituiscono il rendering o TestRunner GIANTS."""
from pathlib import Path
import re
import struct
import xml.etree.ElementTree as ET


def validate(root: Path) -> None:
    mod = root / "FS25_SmartAutoFill"
    desc = ET.parse(mod / "modDesc.xml").getroot()
    version = desc.findtext("version")
    assert version and version in (mod / "scripts/SmartAutoFill.lua").read_text(encoding="utf-8")
    sources = [e.attrib["filename"] for e in desc.findall("extraSourceFiles/sourceFile")]
    assert len(sources) == len(set(sources))
    assert sources.index("scripts/SmartAutoFillUnloadGuard.lua") < sources.index("scripts/SmartAutoFill.lua")
    assert sources.index("scripts/SmartAutoFill.lua") < sources.index("scripts/SmartAutoFillFleet.lua")
    assert sources.index("scripts/SmartAutoFillFleet.lua") < sources.index("scripts/SmartAutoFillMenu.lua")
    assert sources.index("scripts/SmartAutoFillMenu.lua") < sources.index("scripts/SmartAutoFillSettings.lua")
    assert sources.index("scripts/SmartAutoFillSettings.lua") < sources.index("scripts/SmartAutoFillScreen.lua")
    assert sources.index("scripts/SmartAutoFillScreen.lua") < sources.index("scripts/SmartAutoFillCountdown.lua")
    for name in sources:
        assert (mod / name).is_file(), name
    for path in mod.rglob("*.xml"):
        ET.parse(path)
    gui = ET.parse(mod / "gui/SmartAutoFillScreen.xml").getroot()
    ids = [e.attrib["id"] for e in gui.iter() if "id" in e.attrib]
    assert len(ids) == len(set(ids)), "ID duplicati"
    controller = (mod / "scripts/SmartAutoFillScreen.lua").read_text(encoding="utf-8")
    assert "setPhoto" not in controller and "imageFilename" not in controller
    assert not any("Image" in name or "photo" in name.lower() for name in ids)
    callbacks = set(re.findall(r"function SmartAutoFillScreen:(\w+)", controller))
    callbacks.update("onCard" + str(i) for i in range(1, 5))
    for element in gui.iter():
        for key, value in element.attrib.items():
            if key.startswith("on"):
                assert value in callbacks, (element.tag, key, value)
    profiles = {e.attrib["name"]: e for e in gui.findall("GUIProfiles/Profile")}
    native_profiles = {"baseReference", "fs25_textDefault", "newLayer", "dialogFullscreenBg"}
    for element in gui.iter():
        name = element.get("profile")
        if name:
            assert name in profiles or name in native_profiles, name
    for name in profiles:
        seen = set()
        current = name
        while current in profiles:
            assert current not in seen, ("ereditarieta circolare", name)
            seen.add(current)
            current = profiles[current].get("extends")
        assert current in native_profiles, current
    assert profiles["safCard"].find("drawChildrenLast").get("value") == "true"
    assert gui.find(".//Button[@id='closeButton']").get("inputAction") == "MENU_BACK"
    # Tutti i rettangoli del pannello hanno coordinate esplicite e restano
    # entro il contenitore; questo non misura font, scaling o focus nel gioco.
    def rectangle(element, width, height):
        if not element.get("size"):
            return
        w, h = map(float, re.findall(r"(-?\d+(?:\.\d+)?)px", element.get("size")))
        x, y = map(float, re.findall(r"(-?\d+(?:\.\d+)?)px", element.get("position", "0px 0px")))
        assert 0 <= x <= x + w <= width, element.get("id")
        assert 0 <= -y <= -y + h <= height, element.get("id")
        for child in element:
            rectangle(child, w, h)
    panel = gui.find(".//Bitmap[@id='panelBackground']")
    rectangle(panel, 1540, 940)
    texture = (mod / "gui/white.dds").read_bytes()
    assert texture[:4] == b"DDS " and len(texture) == 384
    assert struct.unpack_from("<I", texture, 4)[0] == 124
    assert struct.unpack_from("<II", texture, 12) == (8, 8)
    assert texture[128:] == b"\xff" * 256
    for language in ("it", "en"):
        data = ET.parse(mod / f"l10n/l10n_{language}.xml").getroot()
        names = [e.attrib["name"] for e in data.findall("texts/text")]
        assert len(names) == len(set(names))
        assert "input_SAF_OPEN_MENU" in names
    print(f"OK statico v{version}: {len(sources)} moduli, {len(ids)} controlli GUI, XML, riferimenti, rettangoli e DDS.")


if __name__ == "__main__":
    validate(Path(__file__).resolve().parent)
