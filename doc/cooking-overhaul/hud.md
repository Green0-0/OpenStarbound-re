# Cook hunger gauge (HUD, DESIGN.md 7.4)

Owner: E3. Code: `source/frontend/StarTeamBar.{hpp,cpp}` (all marked `cook:`). Config:
`assets/cook/interface/cook/gauge.config`. Scenario: `testing/assets/sbtest/scenarios/client/ui/cook_gauge.lua`.

## Behaviour
- While the player mode has hunger and the client player's status property `cookQueue` is a non-empty array
  (and the `food` resource has a max > 0), the team bar's `foodBar` progress widget is hidden and the gauge is
  drawn in its place. Otherwise (no property, empty array, vanilla profile without the cook assets, or
  `"enabled": false`) the plain bar is drawn exactly as before.
- Entries are drawn left to right in array order (oldest first). Entry fields read: `amount` (entries with
  `amount <= 0` are ignored), `color` (`"#rrggbb"`/`"#rrggbbaa"`/colour array; invalid -> `plainColor`), `name`
  (missing -> `tooltip.plainName`), `icon` + `directives`. Other fields are ignored.
- Chunk edges: `round(fillWidth * cumulativeAmount / maxFood)` in interface pixels, clamped to the bar, so the
  chunks always tile exactly and the empty remainder is `maxFood - sum`. Chunks that round to 0 px are not drawn
  (still listed in the tooltip). Each fill row has its own shade (`shade`, top to bottom), mimicking the bar art.
- Separators: `separatorWidth` px of `separatorColor` at the right edge of every chunk, also after the last
  chunk when the gauge is not full (`separatorAtEnd`).
- Icons: on chunks at least `icon.minChunkWidth` wide, scaled to fit `icon.maxSize` (and the chunk width minus
  `padding`), centred on the chunk + `offset`; pixels per texel are rounded down to an integer when >= 1, so
  icons stay crisp at every interface scale. Optional silhouette shadow. Missing icon assets are skipped
  (checked once per path, warning logged on load failure).
- Low food: same threshold (`/player.config:foodLowThreshold`) and period (`teambar.config:foodBarFlashTime`)
  as before; the flash is `lowFoodFlashColor` over the whole gauge (icons stay on top).
- Tooltip (hover the gauge, normal tooltip delay): title row `Food  <sum %>`, one row per entry (colour swatch,
  name, share = amount / maxFood), a rule, `Buffs`, then one row per `cookTotals` entry sorted by id (so groups
  `core_`, `def_`, ... cluster). Text: `buffs.config` `buffs.<id>.desc` with `{v}` replaced by |value| (one
  decimal, `.0` dropped; a negative value turns `+{v}` into `-v`); a `desc` without `{v}` is shown as is; no
  `desc` -> `<name or id> +v`. Values with |v| < `minShownValue`, null or false are skipped; at most
  `maxBuffRows` rows then `+N more`. Negative values use `negativeColor`, others `positiveColor`. The values are
  shown as stored (the queue runtime already weights them by share of the full gauge).

## Design notes
- Rendering is done directly through `GuiContext` (solid quads + texture quads in screen pixels computed from
  integer interface coordinates), not widget images: no generated bar images, exact pixel edges, any chunk
  count/colour.
- The team bar pane has size 0 (its widgets sit at negative offsets from its top-left anchor), so the pane
  manager can never hit-test it for a tooltip. The gauge is therefore its own small Hud-layer pane
  (`CookGaugePane`, file-local in `StarTeamBar.cpp`) placed exactly over the food bar rect each frame; it never
  consumes input (clicks pass through to the world) and supplies `createTooltip`. It is displayed in
  `TeamBar::displayed()` and dismissed in `TeamBar::dismissed()` (never from `update()`, because the pane
  manager iterates the Hud layer while updating panes).
- Bar geometry comes from the teambar.config `foodBar` widget, so FU's 60x5 bar and vanilla's 40x4 bar both
  work without a patch; FU overrides `/interface/windowconfig/teambar.config` (food bar size/position only) and
  nothing else in this area, so there is no conflict. `rectAdjust` can grow the gauge if wanted.
- The tooltip is a small custom pane (`CookGaugeTooltip`): variable height, swatches, right-aligned column,
  style from `gauge.config:tooltip`.

## Tuning (gauge.config)
Everything visual: `insets`, `background`, `borderColor`, `emptyColor`, `shade`, `plainColor`, separator keys,
`lowFoodFlashColor`, `icon.*`, `tooltip.*` (texts, colours, padding, line height, font styles). The C++ only has
fallback defaults for missing keys.
