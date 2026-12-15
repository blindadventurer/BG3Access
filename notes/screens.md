# Mod windows (IMGUI), alchemy, pad wheels, item banners

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

### 2026-12-12: mod windows (IMGUI) reader, stage 1, live in the game
- `lua/a11y-graph-imgui.lua` reads IMGUI mod windows (Trials of Tav, MCM) through the graph layer; host hooks in
  a11y-graph-host (modWindow), Ctrl+Tab switches windows (graph-nav). Found windows by scanning `Mods` globals
  (`Mods` itself, not rawget(_G) - that was the first live bug); bg3se `Ext.IMGUI.GetWindows` built, not installed.
- Speech order follows the drawn layout, regrouped: a control without its own label takes the text beside it
  (MCM); a text right after a control in the same cell and before the next separator is its description (Trials
  Config); a text over a paged list is a heading; headings are zones (Ctrl+Up/Down); one-page lists lose their arrows.
- Trials Config: Lone Wolf Mode was already on; "Reset Templates" is the last button of the Config tab.
- Trials buttons that seemed silent: the mod writes its result ("Templates reset") to a text line at the top of
  the window and clears it after 2 s; the reader now says that line when it changes (passiveSpeech).
- Alchemy page of the character panel (page 3, AlchemyPanel, template AlchemyPanelTemplate in
  Public/Game/GUI/Library/CharacterSheetTemplates_k.xaml, DC ls:DCAlchemy) is "page/unsupported" in
  a11y-graph-inventory. Data: Data.PotionRecipes/ElixirRecipes/GrenadeRecipes/CoatingRecipes/Extract*Recipes
  (Recipes, TotalCraftableRecipes), SelectedRecipe (Result.Item, BaseExtract, CanBeCrafted), ChangeSelectedRecipe,
  CraftItems, CreateExtracts, ToggleHideAvailableRecipes; groups expand with ExpandToggle. Not yet built.
- Alchemy page BUILT and checked live 2026-12-12 (probe with CanOwnInput patched): groups are expandable rows
  (ExpandToggle; opened by SetControlValue IsChecked - a raised click did nothing), recipes under them with
  "new"/"missing ingredients", chosen one selected; a recipe is chosen with RunCommand on its row Button
  (Activate chose nothing). Crafting side: result, ingredients joined ("Salt: X, 0/1"), Create item / Create all.
  Not yet heard by the player; extract popup (IngredientsListBox) untested.
- Pad alchemy (Alchemy_c, AlchemyPanel_c.xaml, ContextName Alchemy) added as a followed screen in
  a11y-graph-inventory (alchemyPad): groups RecipesExpander/ExpanderButton, recipes EntryRoot, the focused
  recipe (SelectedRecipe) says ExtractAndCrafting's words as its reason; ExtractAll, IngredientsListBox picks,
  Filters switches, Hints prompts. Offline test only (graph-follow-inventory); not yet heard on the pad.
- Crafting test kit (templates, from Ext.Stats): Potion of Healing = ALCH_Extract_RoguesMorsel
  d85f7014-8063-4eaa-a904-f51cbf59cff6 ("Соли зонтика воровского") + any suspension, e.g. ALCH_Extract_Mergrass
  d08620da-0fa0-413a-88e7-631f901c568e; raw ingredient to extract: CONS_Mushrooms_RoguesMorsel
  a09f8033-f5d8-44de-97ad-09499d967989. Give with server `Osi.TemplateAddTo(tpl, character, n, 1)`.
- Live 2026-12-12 (log-014): keyboard alchemy groups "unavailable" - SetControlValue on the ExpandToggle's
  IsChecked returned false (Nullable<Bool>), while Activate (the click) now toggled it; the group opens by click,
  then by value. Recipe choice by RunCommand works (selected and the craft side drawn a few ticks later).
  "Create item" enabled with the ingredients. Extract all stays (0): the CONS_Mushrooms_RoguesMorsel I gave is not
  taken as extractable; ALCH_Ingredient_Part_SpiderGland 1db12e7c-e88b-4151-af11-4e2010ef319d given x2, count still
  (0) while the panel stayed open - recheck after reopening.
- Extract all (0) solved: every IngredientsToExtract ItemCombination (SharedDev ItemCombos.txt, 63 of them) takes
  THREE of the same ingredient (Object 1..3); no class or skill requirement in the data. Gave a third spider gland
  and Rogue's Morsel (now 3 each).
- Pad quick menu d-pad steps (2026-12-12, experimental, offline-tested): live probe set MenuRadial.SelectedIndex
  by SetControlValue with the stick centred - the game kept it 120 ticks and the follow spoke the item. Snapshot
  padStep "quick/step" (a11y-graph-combat), H.perform lets action "step" through on a followed screen, nav claims
  the d-pad there (up/left back, down/right on, wraps). Not yet heard: whether the game's A opens the item set this
  way. Roll back: remove padStep in inspectQuickMenu.
- Item banner: several items at once are one NewItem banner the game itself words "Получены предметы: 2" with no
  names (heard 2026-12-12); the mod reads it whole.
- Pad action wheel (2026-12-12, offline-tested): the game lets go of HotBarRadial.SelectedIndex set by us within
  ~10 frames (stick centred), so no padStep there. The page's ItemsSource read as no list live (only the pointed
  slot known); the page's own HotBarRadial (inside HotBarList.Tag, an ls.PageView) holds 12 LSRadialListItems,
  DataContext = slot. Now: padBrowse "slots" walks the graph's cursor (empty slots left out; left/right too),
  padUse claims A once the d-pad moved. Set SelectedIndex + TapPad(A) did nothing live: the wheel's A is the hidden LSButton UseSlotBinding, UseSlotCommand(ActionRadials.Tag), Tag nil with the stick centred. Now "use" runs the widget DataContext's UseSlotCommand:Execute(slot) itself.
  Stick moving again returns the cursor and A to the game. Not heard live yet.
- Pad wheels heard working 2026-12-13 (quick menu and action wheel by d-pad, A uses). Back on a d-pad-reached
  wheel slot opens the mod's reader (no pin: nothing is under the stick). Added 2026-12-13: walk to cursor (Backspace) on B+RT always;
  quest guide (Delete) on Back+RT only while the quest helper is "lead" (else unbound, entry.lead). No stop chord:
  the left stick stops every walk (a11y-pad onAxis, the player's choice). Still free: Back+LT, Back+d-pad.
  Both chords heard working 2026-12-13 (log-021: guide x5, log-022: B+RT walk through a door); a far route
  freezes ~1.6 s while route-door searches (keyboard too).
