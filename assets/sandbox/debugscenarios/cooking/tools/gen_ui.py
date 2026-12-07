#!/usr/bin/env python3
"""Writes ../ui/console.config (the Cooking Lab debug pane) and copies the button/textbox
images it uses from the worldgen scenario into ../ui/images/ (so the two scenarios stay
independent). Rerun after editing the layout below.  Needs only the standard library."""
import json
import os
import shutil

HERE = os.path.dirname(os.path.abspath(__file__))
UI = os.path.join(HERE, "..", "ui")
SRC = os.path.join(HERE, "..", "..", "worldgen", "ui")
IMG = "/debugscenarios/cooking/ui/images/"

os.makedirs(os.path.join(UI, "images"), exist_ok=True)
for name in ["body.png", "header.png", "textbox60.png", "textbox120.png", "textbox236.png"] + [
        "btn%d%s.png" % (w, s) for w in (14, 30, 46, 60, 78, 120) for s in ("", "hover", "press")]:
    shutil.copyfile(os.path.join(SRC, name), os.path.join(UI, "images", name))

gui = {
    "background": {"type": "background", "fileHeader": IMG + "header.png", "fileBody": IMG + "body.png", "fileFooter": ""},
    "panefeature": {"type": "panefeature", "anchor": "topLeft", "offset": [4, -40], "positionLocked": False},
}
callbacks = set()
z = [10]


def label(name, x, y, text, color=(170, 180, 200), size=7):
    gui[name] = {"type": "label", "position": [x, y], "value": text, "fontSize": size, "color": list(color)}


def button(name, x, y, width, caption, callback):
    gui[name] = {"type": "button", "position": [x, y],
                 "base": IMG + "btn%d.png" % width, "hover": IMG + "btn%dhover.png" % width,
                 "pressed": IMG + "btn%dpress.png" % width, "pressedOffset": [0, 0],
                 "caption": caption, "fontSize": 7, "callback": callback, "zlevel": 5}
    callbacks.add(callback)


def textbox(name, x, y, width, hint, regex=None):
    gui[name + "Bg"] = {"type": "image", "position": [x, y], "file": IMG + "textbox%d.png" % width, "zlevel": 2}
    tb = {"type": "textbox", "position": [x + 3, y + 2], "size": [width - 6, 9], "hint": hint,
          "fontSize": 7, "escapeKey": "blurTextbox", "zlevel": 3, "callback": "null"}
    if regex:
        tb["regex"] = regex
    gui[name] = tb
    callbacks.add("blurTextbox")


def selector(name, x, y, width, prev_cb, next_cb):
    button(name + "Prev", x, y, 14, "<", prev_cb)
    button(name, x + 16, y, width, "", next_cb)
    button(name + "Next", x + 18 + width, y, 14, ">", next_cb)


# header
label("title", 5, 339, "Cooking Lab", (255, 220, 150), 8)
label("titleHint", 62, 339, "F5 hide/show", (150, 160, 180), 7)
button("rebuildBtn", 116, 337, 46, "Rebuild", "rebuildKitchen")
button("restartBtn", 164, 337, 30, "Reset", "restartScenario")
button("exitBtn", 196, 337, 30, "Exit", "exitScenario")
button("closeBtn", 228, 337, 14, "x", "closePane")

# recipes
label("recipesHead", 6, 324, "RECIPES", (255, 200, 120))
label("planetLabel", 6, 310, "Planet")
selector("planet", 40, 308, 120, "planetPrev", "planetNext")
label("tierLabel", 6, 295, "Tier")
selector("tier", 40, 293, 30, "tierPrev", "tierNext")
label("seedLabel", 120, 295, "Seed")
textbox("seedBox", 144, 293, 60, "random", "[0-9]*")
label("countLabel", 6, 280, "Count")
textbox("countBox", 40, 278, 60, "3", "[0-9]*")
button("giveRecipesBtn", 104, 278, 78, "Give recipes", "giveRecipes")
button("learnRecipesBtn", 184, 278, 60, "Learn", "learnRecipes")

# ingredients
label("ingHead", 6, 264, "INGREDIENTS (from the planet above)", (255, 200, 120))
label("typeLabel", 6, 250, "Type")
selector("itype", 40, 248, 120, "itypePrev", "itypeNext")
label("rarityLabel", 6, 235, "Rarity")
selector("rarity", 40, 233, 120, "rarityPrev", "rarityNext")
button("giveIngBtn", 6, 218, 60, "Give x20", "giveIngredients")
button("mixedBtn", 68, 218, 78, "3 planets x5", "giveMixed")
button("seedsBtn", 148, 218, 46, "Seeds", "giveSeeds")
button("fullSetBtn", 196, 218, 46, "Full set", "giveFullSet")

# foods
label("foodHead", 6, 204, "TEST FOODS (recipe rolled on the planet above)", (255, 200, 120))
label("matchLabel", 6, 190, "Match")
selector("match", 40, 188, 30, "matchPrev", "matchNext")
label("matchHint", 102, 190, "slots from the recipe's planet")
button("eatBtn", 6, 173, 46, "Eat 1", "eatOne")
button("eat3Btn", 54, 173, 60, "Eat 3 kinds", "eatThree")
button("giveFoodBtn", 116, 173, 60, "Give 5", "giveFoods")
button("standardBtn", 178, 173, 60, "Campfire", "giveStandard")

# queue
label("queueHead", 6, 159, "QUEUE / GAUGE", (255, 200, 120))
button("showQueueBtn", 6, 143, 46, "Queue", "showQueue")
button("totalsBtn", 54, 143, 46, "Totals", "printTotals")
button("clearQueueBtn", 102, 143, 46, "Clear", "clearQueue")
button("dieBtn", 150, 143, 46, "Die", "die")
button("statsBtn", 198, 143, 46, "Stats", "showStats")
label("foodLabel", 6, 130, "Food %")
textbox("foodBox", 40, 128, 60, "50", "[0-9.]*")
button("setFoodBtn", 104, 128, 30, "Set", "setFood")
button("food0Btn", 136, 128, 30, "0", "setFood0")
button("food50Btn", 168, 128, 30, "50", "setFood50")
button("food100Btn", 200, 128, 30, "100", "setFood100")

# monsters
label("monsterLabel", 6, 115, "Monster")
textbox("monsterBox", 40, 113, 120, "poptop")
button("spawnBtn", 164, 113, 46, "Spawn", "spawnMonster")
button("killBtn", 212, 113, 30, "Kill", "killPen")

# output
gui["output"] = {"type": "label", "position": [7, 106], "vAnchor": "top", "wrapWidth": 236,
                 "value": "", "fontSize": 7, "lineSpacing": 1.0}

pane = {
    "gui": gui,
    "scripts": ["/debugscenarios/cooking/ui/console.lua"],
    "scriptDelta": 5,
    # Hud layer + not dismissable: Escape (GuiClose) only dismisses Window / ModalWindow panes
    # (PaneManager::sendInputEvent) and BaseScriptPane honours "dismissable", so the lab pane stays
    # up while inventory, kitchen pane etc. still close on Escape. Same as the worldgen control panel.
    "paneLayer": "Hud",
    "dismissable": False,
    "scriptWidgetCallbacks": sorted(callbacks),
}
with open(os.path.join(UI, "console.config"), "w") as f:
    json.dump(pane, f, indent=2)
    f.write("\n")
print("wrote", os.path.join(UI, "console.config"), "with", len(callbacks), "callbacks")
