# Quest helper coverage

For Claude only: this report names every quest and objective of the game. Do not read it to the player.

Made 2026-11-30 19:39 by tools/guide-coverage.ps1. An objective is covered when the helper has at least one
target for it: the journal's own map marker, or an object the story scripts name for one of its steps
(not "defeat" steps, which the helper never offers). Story items are found live and are not counted.
Quests in the hidden "booster" sections are not in the journal and are left out.

## Coverage by act

- Act 1: 66 quests, 587 objectives, covered 479 (82%): marker only 225, script only 76, both 178; no source 108
- Act 2: 30 quests, 223 objectives, covered 183 (82%): marker only 69, script only 49, both 65; no source 40
- Act 3: 45 quests, 322 objectives, covered 256 (80%): marker only 127, script only 50, both 79; no source 66
- Act unknown: 18 quests, 30 objectives, covered 10 (33%): marker only 0, script only 10, both 0; no source 20
- All acts: 1162 objectives, covered 928 (80%)

## Act 1: objectives with no source

### Main Quest

- Ask the Goblin Priestess for Help (GLO_Tadpole_SUB_Priestess): 3 of 3 objectives covered
- Escape the Nautiloid (TUT_NautiloidEscape): 3 of 3 objectives covered
- Find the Githyanki Crèche (GLO_Tadpole_SUB_Creche): 11 of 14 objectives covered
  - Find the Githyanki Crèche. (GLO_Tadpole_SUB_Creche_FindCreche)
  - Find a Githyanki Crèche. (GLO_Tadpole_SUB_Creche_FindCrecheEarly, defeat steps only)
  - Search the Githyanki Crèche. (GLO_Tadpole_SUB_Creche_SearchCreche)
- Follow the Convoy (GLO_Moonrise_SUB_Caravan): 9 of 10 objectives covered
  - Find the cultist camp. (GLO_Moonrise_SUB_Caravan_MeetTheDrider)
- Get Help from Auntie Ethel (GLO_Tadpole_SUB_Hag): 1 of 1 objectives covered
- Get Help from Healer Nettie (GLO_Tadpole_SUB_Apprentice): 4 of 4 objectives covered
- Help Omeluum Investigate the Parasite (GLO_Tadpole_SUB_Society): 5 of 5 objectives covered
- Rescue the Druid Halsin (GLO_Tadpole_SUB_Druid): 10 of 14 objectives covered
  - Celebrate at camp. (GLO_Tadpole_SUB_Druid_Celebrate)
  - Find the druid Halsin. (GLO_Tadpole_SUB_Druid_Learn)
  - Learn more about Halsin. (GLO_Tadpole_SUB_Druid_LearnMoreHalsin)
  - Meet Halsin at camp. (GLO_Tadpole_SUB_Druid_Meet)
- Rescue the Illithids' Captive (TUT_ShadowheartEscape): 2 of 2 objectives covered
- Travel through the Mountain Pass (GLO_PathToMoonrise_SUB_MountainPath): 4 of 6 objectives covered
  - Celebrate with Minthara. (GLO_PathToMoonrise_SUB_MountainPath_Celebration)
  - Raid the Emerald Grove. (GLO_PathToMoonrise_SUB_MountainPath_RaidGrove)
- Travel through the Underdark (GLO_PathToMoonrise_SUB_UnderdarkPath): 5 of 6 objectives covered
  - Explore the Underdark. (GLO_PathToMoonrise_SUB_UnderdarkPath_ExploreUnderdark)

### Personal Quest

- Discover the Artefact's Secrets (GLO_ArtefactDiscovery): 10 of 11 objectives covered
  - Defeat the inquisitor in the Githyanki Crèche. (GLO_ArtefactDiscovery_DefeatInquisitor)
- Forging a Heart (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart): 14 of 19 objectives covered
  - Meet Dammon on the road ahead. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act2)
  - Find Dammon. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act3)
  - Meet Dammon on the road ahead. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_WaitForDammon)
  - Let Dammon sleep on an idea. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act2)
  - Let Dammon sleep on an idea. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act3)
- The Blade of Frontiers (ORI_Avatar_Wyll): 15 of 19 objectives covered
  - Rest at camp. (ORI_Avatar_Wyll_ConfrontKarlach)
  - Rest at camp. Your patron will want to have words. (ORI_Avatar_Wyll_MizorasJudgement)
  - Find the way to Ansur. (ORI_Avatar_Wyll_WyrmwayDragon)
  - Rest at camp and consider your next steps. (ORI_Avatar_Wyll_WyrmwayWyll)
- The Githyanki Warrior (ORI_Avatar_Laezel): 27 of 35 objectives covered
  - Search the Sword Coast for signs of a Githyanki Crèche. (ORI_Avatar_Laezel_ContinueSearch, defeat steps only)
  - Continue your travels. (ORI_Avatar_Laezel_ContinueTravels, defeat steps only)
  - Deal with the Absolute threat at Moonrise Towers. (ORI_Avatar_Laezel_DealWithAbsolute)
  - Search the Sword Coast for signs of a Githyanki Crèche. (ORI_Avatar_Laezel_FindACreche)
  - Find Zorru. (ORI_Avatar_Laezel_FindZorru)
  - Find another way to free Orpheus from his domed prison. (ORI_Avatar_Laezel_GetKeyToOrpheus)
  - Find a way to free Orpheus from his domed prison. (ORI_Avatar_Laezel_RemoveOrpheusPrison)
  - Continue to search for a Githyanki Crèche. (ORI_Avatar_Laezel_SearchForCluesForACreche)
- The Grand Duke (ORI_Avatar_Wyll_SUB_Duke): 6 of 13 objectives covered
  - Search for Grand Duke Ravengard in the city. (ORI_Avatar_Wyll_SUB_Duke_BeforeMizora)
  - Lead Ravengard to safety. (ORI_Avatar_Wyll_SUB_Duke_EscortIRN)
  - Search for Grand Duke Ravengard in the city. (ORI_Avatar_Wyll_SUB_Duke_FindIRN)
  - Rest in camp. (ORI_Avatar_Wyll_SUB_Duke_FoundDeadInIRN)
  - Pursue Ravengard's captors to Baldur's Gate. (ORI_Avatar_Wyll_SUB_Duke_Pursue)
  - Rescue Grand Duke Ravengard. (ORI_Avatar_Wyll_SUB_Duke_RescueIRN)
  - Search for Grand Duke Ravengard. (ORI_Avatar_Wyll_SUB_Duke_Search)
- The Wizard of Waterdeep (ORI_Avatar_Gale): 11 of 16 objectives covered
  - Face the Elder Brain. (ORI_Avatar_Gale_Finale_NoBook)
  - Stabilise the orb by consuming magical items. (ORI_Avatar_Gale_Hunt)
  - Seek another means of defeating the Elder Brain. (ORI_Avatar_Gale_ReflectHeart)
  - Continue your adventure. (ORI_Avatar_Gale_Sate)
  - Escape the nautiloid (ORI_Avatar_Gale_Start)

### Githyanki Crèche

- Find the Blood of Lathander (CRE_BloodOfLathander): 3 of 7 objectives covered
  - Explore the Secret Chamber. (CRE_BloodOfLathander_ExplorePassage)
  - Find a purpose for the Dawnmaster's Crest.  (CRE_BloodOfLathander_FindCrestsPurpose_OUTDATED)
  - Find the true Blood of Lathander. (CRE_BloodOfLathander_FindRelic)
  - Get past the Secret Chamber's Lathanderian traps.  (CRE_BloodOfLathander_GetThroughTraps_OUTDATED)
- Reclaim the Blue Jay's Nest (CRE_ReclaimTheNest): 2 of 2 objectives covered
- Steal a Githyanki Egg (CRE_Hatchery): 3 of 3 objectives covered

### Druids' Grove

- Defeat the Goblins (DEN_Conflict_SUB_Goblin): 7 of 7 objectives covered
- Find Doni (DEN_FindingDoni): 2 of 2 objectives covered
- Find Your Belongings (DEN_Thieflings): 4 of 4 objectives covered
- Investigate Kagha (DEN_Conflict_SUB_Ritual): 4 of 5 objectives covered
  - Fight the Shadow Druids. (DEN_Conflict_SUB_Ritual_FightSD)
- Investigate the Beach (DEN_HarpyMeal): 6 of 6 objectives covered
- Kill Kagha (DEN_Conflict_SUB_Murder): 2 of 3 objectives covered
  - Fight the druids. (DEN_Conflict_SUB_Murder_Fight)
- Raid the Emerald Grove (DEN_Conflict_SUB_AoD): 13 of 13 objectives covered
- Rescue Volo (DEN_VoloAdventure): 2 of 2 objectives covered
- Return the Locket (DEN_RobbedAdventurer): 2 of 2 objectives covered
- Save Arabella (DEN_SnakeCourt): 4 of 4 objectives covered
- Save the First Druid (DEN_Conflict_SUB_Halsin): 8 of 9 objectives covered
  - Find the druid Halsin. (DEN_Conflict_SUB_Halsin_Learn_OUTDATED)
- Save the Goblin Sazza (DEN_CapturedGoblin): 5 of 5 objectives covered
- Save the Refugees (DEN_Conflict): 12 of 15 objectives covered
  - Destroy the Emerald Grove. (DEN_Conflict_DestroyGrove)
  - Make the tieflings leave. (DEN_Conflict_ForceTieflingsOut)
  - Help the Emerald Grove. (DEN_Conflict_HelpGrove)
- Steal the Sacred Idol (DEN_IdolTheft): 3 of 6 objectives covered
  - Defend the Emerald Grove from the goblin attack. (DEN_IdolTheft_CompleteRaid)
  - Fight the druids. (DEN_IdolTheft_FightDruids)
  - Give the Idol of Silvanus to Mol. (DEN_IdolTheft_GiveIdolAfterRaid)

### Underdark

- Avenge Glut's Circle (UND_BroodingSovereign): 8 of 8 objectives covered
- Blind the Absolute (UND_CaveIn_SUB_Eye): 1 of 1 objectives covered
- Cure the Poisoned Gnome (UND_DuergarPoison): 3 of 3 objectives covered
- Defeat the Duergar Intruders (UND_MyconidCircle): 3 of 3 objectives covered
- Deliver Nere's Head (UND_MyconidRevenge): 5 of 5 objectives covered
- Find Explosives (UND_CaveIn_SUB_Smokepowder): 4 of 5 objectives covered
  - Keep searching for explosives. (UND_CaveIn_SUB_Smokepowder_SearchMore)
- Find the Missing Boots (UND_LoneDuergar): 3 of 3 objectives covered
- Find the Mushroom Picker (UND_MushroomHunter): 8 of 8 objectives covered
- Free True Soul Nere (UND_CaveIn): 4 of 4 objectives covered
- Get Past the Rubble (UND_AdamantineForge_SUB_Rubble): 1 of 1 objectives covered
- Help the Spirit of the Amulet (UND_MonkAmulet): 3 of 5 objectives covered
  - Find out what the spirit of the amulet wants. (UND_MonkAmulet_GetAmuletQuest)
  - Find Shirra Clarwen. (UND_MonkAmulet_Reunion)
- Save the Grymforge Gnomes (UND_GnomeRescue): 5 of 5 objectives covered
- The Adamantine Forge (UND_AdamantineForge): 6 of 6 objectives covered

### Nautiloid Crash Region

- Destroy the Ancient Tome (FOR_DangerousBook_SUB_EvilTome): 1 of 1 objectives covered, act from section
- Explore the Ruins (CHA_Chapel): 5 of 5 objectives covered
- Find the Missing Shipment (PLA_ZhentShipment): 14 of 14 objectives covered
- Find the Nightsong (SHA_Nightsong): 17 of 20 objectives covered
  - Enter the secret passage. (SHA_Nightsong_EnterTemple)
  - Explore the Underdark. (SHA_Nightsong_EnterUnderdark)
  - Retrieve the Nightsong from the Gauntlet of Shar. (SHA_Nightsong_SharTemple)
- Finish the Masterwork Weapon (FOR_IncompleteMasterwork): 2 of 4 objectives covered
  - Find the blueprints. (FOR_IncompleteMasterwork_FindPlans)
  - Find a Sussur Tree. (FOR_IncompleteMasterwork_FindSussurBark)
- Free Lae'zel (CHA_LaezelRecruit): 9 of 9 objectives covered
- Free the Artist (GLO_DoubtingArtist): 16 of 16 objectives covered
- Hunt the Devil (PLA_PaladinsOfTyr): 8 of 8 objectives covered
- Rescue the Gnome (FOR_UnfortunateGnome): 5 of 5 objectives covered
- Rescue the Grand Duke (PLA_GrandDukeRescue): 13 of 15 objectives covered
  - Take a long rest in camp. (PLA_GrandDukeRescue_FoundDeadInIRN)
  - Search for Grand Duke Ravengard. (PLA_GrandDukeRescue_SearchBeforeMizora)
- Rescue the Trapped Man (PLA_StuckHalfElf): 9 of 9 objectives covered
- Save Mayrina (HAG_HagSpawn): 6 of 8 objectives covered
  - Rescue Mayrina.  (HAG_HagSpawn_RescueMayrina)
  - Decide Connor's fate. (HAG_HagSpawn_Resurrected)
- Search the Cellar (FOR_DangerousBook): 4 of 6 objectives covered
  - Search the city for a way to finish the Necromancy of Thay. (FOR_DangerousBook_ReachedBG)
  - Investigate the cellar. (FOR_DangerousBook_SearchLab)
- Unlock the Ancient Tome (FOR_DangerousBook_SUB_UseTome): 10 of 10 objectives covered

### Companions

- The Blade of Frontiers (ORI_COM_Wyll): 15 of 20 objectives covered
  - Continue to travel with Wyll and Karlach. (ORI_COM_Wyll_ConfrontKarlach)
  - Rest at camp. (ORI_COM_Wyll_MizorasJudgement)
  - Talk to Wyll about Karlach. (ORI_COM_Wyll_PostKarlach)
  - Find the way to Ansur. (ORI_COM_Wyll_WyrmwayDragon)
  - Talk to Wyll. (ORI_COM_Wyll_WyrmwayWyll)
- The Githyanki Warrior (ORI_COM_Laezel): 36 of 54 objectives covered
  - Search the Sword Coast for signs of a Githyanki Crèche. (ORI_COM_Laezel_ContinueCrecheSearch, defeat steps only)
  - Deal with the Absolute threat at Moonrise Towers. (ORI_COM_Laezel_DealWithAbsolute)
  - Find a way to free Orpheus from his domed prison. (ORI_COM_Laezel_FindCluesAboutOrphicHammer)
  - Break Orpheus' chains. (ORI_COM_Laezel_FindKeyToOrpheus)
  - Find Zorru. (ORI_COM_Laezel_FindZorru)
  - Give Lae'zel time to think. (ORI_COM_Laezel_GiveTime)
  - Tell Lae'zel we found the Githyanki Crèche. (ORI_COM_Laezel_GoBackToMountainpass)
  - Help Lae'zel find a Githyanki Crèche. (ORI_COM_Laezel_HelpFindCreche)
  - Continue searching for a Githyanki Crèche near the mountain pass in the northwest. (ORI_COM_Laezel_HelpFindCrecheLocation)
  - Help Lae'zel regain Vlaakith's favour. (ORI_COM_Laezel_MakeUpToVlaakith, defeat steps only)
  - Search for Lae'zel. (ORI_COM_Laezel_MissingAtMountainpass)
  - Talk to Lae'zel about her business at the Githyanki Crèche. (ORI_COM_Laezel_PointOfNoReturnNoCreche)
  - Speak to Lae'zel about the events at the Githyanki Crèche. (ORI_COM_Laezel_TalkToLaezelAboutBetrayal)
  - Talk to Lae'zel about Orpheus. (ORI_COM_Laezel_TalkToLaezelAboutOrpheus)
  - Talk to Lae'zel. (ORI_COM_Laezel_TalkToLaezelAboutWhatsNext)
  - Talk to Lae'zel about Raphael's deal. (ORI_COM_Laezel_TalkToLaezelAfterRaphael)
  - Speak to Lae'zel about the incident with the zaith'isk. (ORI_COM_Laezel_TalkToLaezelAfterZaithisk)
  - Continue to fight the threat of the Absolute. (ORI_COM_Laezel_UnableToFinishCreche)
- The Grand Duke (ORI_COM_Wyll_SUB_Duke): 7 of 13 objectives covered
  - Search for Grand Duke Ravengard in the city. (ORI_COM_Wyll_SUB_Duke_BeforeMizora)
  - Lead Ravengard to safety. (ORI_COM_Wyll_SUB_Duke_EscortIRN)
  - Search for Grand Duke Ravengard in the city. (ORI_COM_Wyll_SUB_Duke_FindIRN)
  - Take a long rest in camp. (ORI_COM_Wyll_SUB_Duke_FoundDeadInIRN)
  - Pursue Ravengard's captors to Baldur's Gate. (ORI_COM_Wyll_SUB_Duke_Pursue)
  - Rescue Grand Duke Ravengard. (ORI_COM_Wyll_SUB_Duke_RescueIRN)
- The Hellion's Heart (ORI_COM_Karlach_SUB_ForgingOfTheHeart): 15 of 21 objectives covered
  - Meet Dammon on the road ahead. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act2)
  - Find Dammon. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act3)
  - Find an infernal mechanic. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_FindMechanic)
  - Let Dammon sleep on a solution. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_WaitForDammon)
  - Let Dammon sleep on a solution. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act2)
  - Let Dammon sleep on a solution. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act3)
- The Wizard of Waterdeep (ORI_COM_Gale): 11 of 16 objectives covered
  - Seek another means of defeating the elder brain. (ORI_COM_Gale_DiscussHeart)
  - Find 'The Annals of Karsus' in the Sorcerous Sundries vaults. (ORI_COM_Gale_FindBook3)
  - Treat Gale's condition. (ORI_COM_Gale_Hunt)
  - Prepare for Gale to request a magic item. (ORI_COM_Gale_Prepare)
  - Continue your journey. (ORI_COM_Gale_Sate)

## Act 2: objectives with no source

### Main Quest

- Defeat Ketheric Thorm (MOO_EndKetheric): 3 of 5 objectives covered
  - Escape Balthazar's lab. (MOO_EndKetheric_BalthazarLab)
  - Search the Colony for Ketheric. (MOO_EndKetheric_FindKetheric)
- Find Ketheric Thorm's Relic (GLO_Moonrise_SUB_Relic): 15 of 16 objectives covered
  - Follow the secret passage. (GLO_Moonrise_SUB_Relic_SearchTemple)
- Get Orin's Netherstone (LOW_FindBhaalTemple): 7 of 8 objectives covered
  - Search Baldur's Gate for Orin. (GLO_Orin_ContolGem_FindOrin)
- Seek Protection from the Shadow Curse (GLO_Moonrise_SUB_Shadowcurse): 18 of 21 objectives covered
  - Find protection from the shadow curse. (GLO_Moonrise_SUB_Shadowcurse_FindAnotherWay)
  - Find a Moonlantern. (GLO_Moonrise_SUB_Shadowcurse_FindNewLantern)
  - Speak to the Harpers. (GLO_Moonrise_SUB_Shadowcurse_TalkToHarpers)

### Personal Quest

- Call of the Blood (ORI_Avatar_Astarion): 7 of 9 objectives covered
  - Seek Raphael. (ORI_Avatar_Astarion_FindRaphael)
  - Wait... (ORI_Avatar_Astarion_WaitRaphael)
- The Chosen of Shar (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar): 7 of 9 objectives covered
  - Explore the Gauntlet of Shar. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_ExploreTemple)
  - Find the lair of the Dark Justiciars. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_FindLair)
- The Urge (ORI_Avatar_DarkUrge): 6 of 16 objectives covered
  - Who am I? I can choose... (ORI_Avatar_DarkUrge_BhaalResisted)
  - DESTROY THE GATE IN BHAAL'S NAME! (ORI_Avatar_DarkUrge_BhaalWon)
  - Go on! Kill another one! (ORI_Avatar_DarkUrge_ExperiencedUrges)
  - Stop resisting the Urge! (ORI_Avatar_DarkUrge_ExperiencedUrgesResisted)
  - What happened to Alfira? (ORI_Avatar_DarkUrge_FailedKillAlfira)
  - What happened to Quil? (ORI_Avatar_DarkUrge_FailedKillQuil)
  - Follow your dreams! (ORI_Avatar_DarkUrge_FirstDream)
  - Get over it! Spill more blood! (ORI_Avatar_DarkUrge_KilledAlfira)
  - Reflect on your misbehaviour. (ORI_Avatar_DarkUrge_SparedIsobel)
  - Be yourself! Think dirty thoughts! (ORI_Avatar_DarkUrge_Start)

### Shadow-Cursed Lands

- Find Arabella's Parents (TWN_FindArabellasParents): 3 of 5 objectives covered, act from section
  - Speak to Arabella. (TWN_FindArabellasParents_BodiesStart)
  - Tell Arabella about her parents. (TWN_FindArabellasParents_FoundBodies)
- Find Mol (LOW_FindMol): 5 of 6 objectives covered
  - Find Mol in Baldur's Gate. (LOW_FindMol_MolContract)
- Lift the Shadow Curse (SCL_LiftingTheCurse): 10 of 11 objectives covered
  - Look for clues as to Thaniel's whereabouts. (SCL_LiftingTheCurse_HelpHalsin)
- Rescue Wulbren (MOO_GnomeRescue): 10 of 11 objectives covered
  - Find Wulbren. (MOO_GnomeRescue_Locate)
- Rescue the Tieflings (HAV_SaveTieflingPrisoners): 4 of 11 objectives covered
  - Protect the gnomes. (HAV_SaveTieflingPrisoners_Cover)
  - Assist the tieflings' escape through the tunnels. (HAV_SaveTieflingPrisoners_EscapeBoat)
  - Assist the tieflings' escape through prison. (HAV_SaveTieflingPrisoners_EscapeDocks)
  - Find the tieflings' safe harbour. (HAV_SaveTieflingPrisoners_FindHaven)
  - Break the tieflings out of captivity. (HAV_SaveTieflingPrisoners_FoundTieflings)
  - Break the tieflings out of captivity. (HAV_SaveTieflingPrisoners_NoHelpGnomes)
  - Meet the tieflings in Last Light. (HAV_SaveTieflingPrisoners_ReturnToHaven)
- Wake Up Art Cullagh (SCL_CursedFist): 4 of 5 objectives covered
  - Wake Art Cullagh. (SCL_CursedFist_WakeArt)

### Companions

- The Chosen of Shar (ORI_COM_ShadowHeart_SUB_Justiciar): 9 of 11 objectives covered
  - Explore the Gauntlet of Shar. (ORI_COM_Shadowheart_SUB_Justiciar_ExploreTemple)
  - Find the Dark Justiciar's lair. (ORI_COM_Shadowheart_SUB_Justiciar_SearchLair)
- The High Harper (ORI_HighHarper): 15 of 16 objectives covered
  - Confront Minsc. (ORI_HighHarper_TakeOutMinsc)
- The Pale Elf (ORI_COM_Astarion): 8 of 11 objectives covered
  - ORI_COM_Astarion_EscapeFromKennel (ORI_COM_Astarion_EscapeFromKennel)
  - Seek out the devil Raphael. (ORI_COM_Astarion_FindRaphael)
  - Await Raphael's next appearance. (ORI_COM_Astarion_WaitRaphael)

## Act 3: objectives with no source

### Main Quest

- Confront the Elder Brain (GLO_DealWithTheBrain): 8 of 11 objectives covered
  - Obtain the three Netherstones. (GLO_DealWithTheBrain_FindNetherStones)
  - Follow the Chosen to Baldur's Gate. (GLO_DealWithTheBrain_GoToBG)
  - Talk to the Emperor. (GLO_DealWithTheBrain_TalkToEmperor)
- Impress the Murder Tribunal (LOW_FindBhaalTemple_UnholyAssassin): 4 of 5 objectives covered
  - Kill to gain access to the Bhaalist Murder Tribunal. (LOW_FindBhaalTemple_SUB_BecomeUnholyAssassin)
- Investigate the Murders (LOW_FindBhaalTemple_FollowMurders): 9 of 11 objectives covered
  - Follow the bloody trail of murders in Baldur's Gate. (LOW_FindBhaalTemple_SUB_GortashHint)
  - Find the victims on the Bhaalist target list. (LOW_FindBhaalTemple_SUB_StopMurdersList)
- Rescue Orin's Victim (LOW_FindBhaalTemple_SUB_FreeVictim): 5 of 10 objectives covered
  - Submit to the Bhaalist Murder Tribunal. (LOW_FindBhaalTemple_SUB_FreeVictim_AnointAtMurderTribunal)
  - Check up on the victim. (LOW_FindBhaalTemple_SUB_FreeVictim_CheckOnVictim)
  - Take down the Steel Watch. (LOW_FindBhaalTemple_SUB_FreeVictim_FindMessageAfterFoughtSteelWatch)
  - Kill Gortash. (LOW_FindBhaalTemple_SUB_FreeVictim_FindMessageToKillGortash)
  - Save Orin's victim. (LOW_FindBhaalTemple_SUB_FreeVictim_Victim)

### Personal Quest

- Daughter of Darkness (ORI_Avatar_ShadowHeart): 8 of 16 objectives covered
  - Traverse the shadow-cursed lands. (ORI_Avatar_Shadowheart_ClearWay)
  - Defeat Viconia and her followers. (ORI_Avatar_Shadowheart_DefeatViconia)
  - Find a Sharran lookout. (ORI_Avatar_Shadowheart_FindHandler)
  - Learn more of your past from Dame Aylin. (ORI_Avatar_Shadowheart_FindNightsong)
  - Find a way into the Cloister. (ORI_Avatar_Shadowheart_GainCultEntry)
  - Punish Ketheric Thorm for betraying Lady Shar. (ORI_Avatar_Shadowheart_KillKetheric)
  - Purge the heretics. (ORI_Avatar_Shadowheart_PurgeHeretics)
  - Investigate the ancient temple of Lady Shar. (ORI_Avatar_Shadowheart_SharTemple)
- Deal with the Devil (GLO_RaphaelDeal): 5 of 6 objectives covered
  - Defeat Raphael. (GLO_RaphaelDeal_DefeatRaphael)
- Free Orpheus (GLO_FreeOrpheus): 11 of 14 objectives covered
  - Defeat Raphael. (GLO_FreeOrpheus_DefeatRaphael)
  - Find a way to free Orpheus. (GLO_FreeOrpheus_FindSolution)
  - Obtain the Orphic Hammer. (GLO_FreeOrpheus_OrphicHammer)
- Servant of None (ORI_Avatar_Karlach): 2 of 8 objectives covered
  - Deal with the paladins. (ORI_Avatar_Karlach_DefeatPaladins)
  - Escape the Hells. (ORI_Avatar_Karlach_EscapeAvernus)
  - Patch up the heart. (ORI_Avatar_Karlach_ExploreSwordCoast)
  - Live free. (ORI_Avatar_Karlach_ExploreSwordCoast_AfterPaladins)
  - Find Gortash. (ORI_Avatar_Karlach_HuntGortash)
  - Save the city. (ORI_Avatar_Karlach_SaveTheCity)

### Baldur's Gate

- Aid the Underduke (LOW_Guildhall): 13 of 15 objectives covered
  - Help Jaheira find Minsc. (LOW_Guildhall_HelpJaheiraFindMinsc)
  - Search for the Stone Lord. (LOW_Guildhall_JaheiraLeftWhileRescueingMinsc)
- Avenge the Ironhands (LOW_Foundry): 6 of 11 objectives covered
  - Find another way to destroy the Steel Watch Foundry. (LOW_Foundry_Destroy_FindAnotherWay)
  - Speak to Wulbren. (LOW_Foundry_Destroy_Report)
  - Search for the gnomes. (LOW_Foundry_FindGnomes)
  - Follow the gnomes. (LOW_Foundry_FollowGnome)
  - Meet the Ironhand Gnomes in Baldur's Gate. (LOW_Foundry_MeetIronhands)
- Help the Devilish Ox (WYR_DevilishOx): 0 of 4 objectives covered, act from section
  - Smuggle the creature into the city. (WYR_DevilishOx_AgreedToHelp)
  - Smuggle the creature into the city. (WYR_DevilishOx_AgreedToHelpAfterDisagree)
  - Defeat the strange creature. (WYR_DevilishOx_DefeatCreature)
  - Help the strange creature. (WYR_DevilishOx_DidntAgreeToHelp)
- Investigate Cazador's Palace (WYR_CazadorPalace): 7 of 8 objectives covered
  - Investigate the Szarr Palace. (WYR_CazadorPalace_InvestigatePalace)
- Investigate the House of Grief (LOW_InvestigateSharrans): 8 of 9 objectives covered
  - Fight Viconia and her Sharran cult. (LOW_InvestigateSharrans_ViconiaFight)
- Investigate the Suspicious Toys (WYR_Donations): 7 of 11 objectives covered
  - Find and confront the toymaker Arfur Gregorio. (WYR_Donations_FindArfur)
  - Find and confront the toymaker Arfur Gregorio. (WYR_Donations_FindArfurAfter)
  - Find the dangerous toy donations. (WYR_Donations_FindDonations)
  - Find the dangerous toy donator. (WYR_Donations_FindDonator)
- Save Hope (LOW_SaveHope): 7 of 9 objectives covered
  - Defeat Raphael. (LOW_SaveHope_DefeatRaphael)
  - Find the way to save Hope. (LOW_SaveHope_FindWay)
- Save the Gondians (LOW_SaveGondians): 13 of 15 objectives covered
  - Check on the survivors. (LOW_SaveGondians_TalktoSurvivors)
  - Save the rest of the Gondians. (LOW_SaveGondians_ZannerDead_SaveSurvivors, defeat steps only)
- Solve the Open Hand Temple Murders (WYR_OpenHandMurder): 7 of 8 objectives covered
  - Find the lock to fit the flower key. (WYR_OpenHandMurder_Key)
- Stop the Presses (LOW_StopTheGazette): 3 of 4 objectives covered
  - Check the next edition of the Baldur's Mouth Gazette. (LOW_StopTheGazette_ArticleLoaded)

### Companions

- Daughter of Darkness (ORI_COM_ShadowHeart): 5 of 15 objectives covered
  - Confront Viconia (ORI_COM_Shadowheart_ConfrontViconia)
  - Defeat Viconia and her followers. (ORI_COM_Shadowheart_DefeatViconia)
  - Find a Sharran Lookout. (ORI_COM_Shadowheart_FindHandler)
  - Learn about Shadowheart's past from Dame Aylin. (ORI_COM_Shadowheart_FindNightsong)
  - Find a way into the Cloister. (ORI_COM_Shadowheart_GainCultEntry)
  - Defeat Ketheric Thorm. (ORI_COM_Shadowheart_KillKetheric)
  - Defeat Viconia and her followers. (ORI_COM_Shadowheart_PurgeHeretics)
  - Help Shadowheart save her parents. (ORI_COM_Shadowheart_SaveParents)
  - Investigate the Gauntlet of Shar. (ORI_COM_Shadowheart_SharTemple)
  - Continue travelling with Shadowheart. (ORI_COM_Shadowheart_Travel, defeat steps only)
- Our Fiery Friend (ORI_COM_Karlach): 6 of 10 objectives covered
  - Face Lord Gortash. (ORI_COM_Karlach_ConfrontGortash_AfterPrison)
  - Continue travelling with Karlach. (ORI_COM_Karlach_SaveTheCity)
  - Find safe harbour and speak to Karlach. (ORI_COM_Karlach_SawGortash)
  - Find Lord Gortash. (ORI_COM_Karlach_TrackDownGortash)

## Act unknown: objectives with no source

### Main Quest

- A Fitting Farewell (EPI_EnjoyParty): 0 of 1 objectives covered, act from unknown
  - Attend Withers' Gathering (EPI_EnjoyParty_TalkToAttendees)
- Control the Elder Brain (GLO_DealWithTheBrain_SUB_Dominate): 0 of 1 objectives covered, act from unknown
  - Dominate the Netherbrain. (GLO_DealWithTheBrain_DominateTheBrain)
- Destroy the Elder Brain (GLO_DealWithTheBrain_SUB_Destroy): 0 of 1 objectives covered, act from unknown
  - Destroy the Netherbrain. (GLO_DealWithTheBrain_DestroyTheBrain)
- Find a Cure (GLO_Tadpole): 1 of 2 objectives covered, act from unknown
  - Find the source of the parasite. (GLO_Tadpole_FindSource)

### Personal Quest

- A Familiar Face (ORI_Avatar_ShadowHeart_SUB_OldFriend): 1 of 2 objectives covered, act from unknown
  - Find your childhood friend. (ORI_Avatar_ShadowHeart_SUB_OldFriend_FindFriend)
- Discover the History of Prince Orpheus (GLO_PrinceOrpheus): 1 of 3 objectives covered, act from unknown
  - Discover the fate of Prince Orpheus. (GLO_PrinceOrpheus_DecipheredAllBooks)
  - Discover a method of deciphering the Orpheus texts. (GLO_PrinceOrpheus_DidntDecipher)
- Embrace Your Potential (GLO_UnleashPowers): 1 of 4 objectives covered, act from unknown
  - Harvest the parasite's memories. (GLO_UnleashPowers_Consume)
  - Explore the powers your parasite gives you. (GLO_UnleashPowers_FindTadpole)
  - Commune with the Astral-Touched Tadpole.  (GLO_UnleashPowers_UseAstralTadpole)
- Fulfil the Deal (GLO_RaphaelDeal_SUB_FulfillDeal): 0 of 1 objectives covered, act from unknown
  - Obtain the Crown of Karsus. (GLO_RaphaelDeal_SUB_FulfillDeal_Crown)
- Open your Scars (ORI_Avatar_DarkUrge_OldFriends): 0 of 1 objectives covered, act from unknown
  - Find old friends. (ORI_Avatar_DarkUrge_OldFriends_Start)
- The Prince of the Comet (ORI_Avatar_Laezel_SUB_OrpheusFuture): 0 of 2 objectives covered, act from unknown
  - Defeat the Netherbrain. (ORI_Avatar_Laezel_SUB_OrpheusFuture_DefeatBrain)
  - Free Orpheus from the artefact. The True Heir must rise. (ORI_Avatar_Laezel_SUB_OrpheusFuture_FreeOrpheus)
- Vlaakith's Will (ORI_Avatar_Laezel_SUB_VlaakithFuture): 0 of 2 objectives covered, act from unknown
  - Kill Orpheus once he is freed. (ORI_Avatar_Laezel_SUB_VlaakithFuture_KillOrpheus)
  - Kill Orpheus once the Netherbrain is defeated. (ORI_Avatar_Laezel_SUB_VlaakithFuture_KillOrpheusAfterBrain)

### Companions

- A Familiar Face (ORI_COM_ShadowHeart_SUB_OldFriend): 0 of 1 objectives covered, act from unknown
  - Find Shadowheart's old friend. (ORI_COM_Shadowheart_SUB_OldFriend_FindFriend)
- In Case of Death... (ORI_COM_Gale_Letter): 3 of 4 objectives covered, act from unknown
  - Play the correct melody. (ORI_COM_Gale_PlayNotes)
- Proceed without reaching the githyanki créche. (ORI_COM_Laezel_SUB_ProceedWithoutCreche): 0 of 2 objectives covered, act from unknown
  - Forego returning to the créche and confront the threat at Moonrise Towers. (ORI_COM_Laezel_SUB_ProceedWithoutCreche_AfterVisiting)
  - Circumvent the créche and confront the threat at Moonrise Towers. (ORI_COM_Laezel_SUB_ProceedWithoutCreche_BeforeVisiting)

## Act 1 against IGN's walkthrough

Quest titles from tools/data/ign-act1.txt, matched to the game's English quest titles.

Found in the mod's data:

- Prologue: Escape the Nautiloid -> TUT_NautiloidEscape, act 1, 3 of 3 objectives covered
- Main quest: Finding a Cure ~ Find a Cure (close title) -> GLO_Tadpole, act unknown (no marker; spans acts), 1 of 2 objectives covered
- Main quest: Get Help from Healer Nettie -> GLO_Tadpole_SUB_Apprentice, act 1, 4 of 4 objectives covered
- Main quest: Find the Githyanki Creche -> GLO_Tadpole_SUB_Creche, act 1, 11 of 14 objectives covered
- Main quest: Rescuing the Druid Halsin ~ Rescue the Druid Halsin (close title) -> GLO_Tadpole_SUB_Druid, act 1, 10 of 14 objectives covered
- Main quest: Reach Moonrise Towers ~ Infiltrate Moonrise Towers (close title) -> GLO_Moonrise, act 2, 9 of 9 objectives covered
- Main quest: Get Help From Auntie Ethel -> GLO_Tadpole_SUB_Hag, act 1, 1 of 1 objectives covered
- Main quest: Tell Omeluum About the Parasite = Help Omeluum Investigate the Parasite (journal title, IGN words it its own way) -> GLO_Tadpole_SUB_Society, act 1, 5 of 5 objectives covered
- Main quest: Travel to Moonrise Towers (Underdark Route) ~ Travel to Moonrise Towers (close title) -> GLO_PathToMoonrise, act unknown (no marker; spans acts), 1 of 1 objectives covered
- Main quest: Travel to Moonrise Towers (Mountain Pass Route) = Travel through the Mountain Pass (journal title, IGN words it its own way) -> GLO_PathToMoonrise_SUB_MountainPath, act 1, 4 of 6 objectives covered
- Nautiloid Crash Region: Free Lae'zel -> CHA_LaezelRecruit, act 1, 9 of 9 objectives covered
- Nautiloid Crash Region: Explore the Ruins -> CHA_Chapel, act 1, 5 of 5 objectives covered
- Nautiloid Crash Region: Find the Nightsong -> SHA_Nightsong, act 1, 17 of 20 objectives covered
- Nautiloid Crash Region: Save Mayrina -> HAG_HagSpawn, act 1, 6 of 8 objectives covered
- Nautiloid Crash Region: Rescue the Gnome -> FOR_UnfortunateGnome, act 1, 5 of 5 objectives covered
- Nautiloid Crash Region: Search the Cellar -> FOR_DangerousBook, act 1, 4 of 6 objectives covered
- Nautiloid Crash Region: Unlock the Ancient Tome -> FOR_DangerousBook_SUB_UseTome, act 1, 10 of 10 objectives covered
- Nautiloid Crash Region: Finish the Masterwork Weapon -> FOR_IncompleteMasterwork, act 1, 2 of 4 objectives covered
- Nautiloid Crash Region: Hunt the Devil -> PLA_PaladinsOfTyr, act 1, 8 of 8 objectives covered
- Nautiloid Crash Region: Find the Missing Shipment -> PLA_ZhentShipment, act 1, 14 of 14 objectives covered
- Nautiloid Crash Region: Rescue the Trapped Man -> PLA_StuckHalfElf, act 1, 9 of 9 objectives covered
- Nautiloid Crash Region: Rescue the Grand Duke -> PLA_GrandDukeRescue, act 1, 13 of 15 objectives covered
- Druids' Grove: Save the Refugees -> DEN_Conflict, act 1, 12 of 15 objectives covered
- Druids' Grove: Investigate Kagha -> DEN_Conflict_SUB_Ritual, act 1, 4 of 5 objectives covered
- Druids' Grove: Defeat the Goblins -> DEN_Conflict_SUB_Goblin, act 1, 7 of 7 objectives covered
- Druids' Grove: Raid the Emerald Grove -> DEN_Conflict_SUB_AoD, act 1, 13 of 13 objectives covered
- Druids' Grove: Save Arabella -> DEN_SnakeCourt, act 1, 4 of 4 objectives covered
- Druids' Grove: Save the Goblin Sazza -> DEN_CapturedGoblin, act 1, 5 of 5 objectives covered
- Druids' Grove: Investigate the Beach -> DEN_HarpyMeal, act 1, 6 of 6 objectives covered
- Druids' Grove: Steal the Sacred Idol -> DEN_IdolTheft, act 1, 3 of 6 objectives covered
- Druids' Grove: Rescue Volo -> DEN_VoloAdventure, act 1, 2 of 2 objectives covered
- Underdark: Find the Mushroom Picker -> UND_MushroomHunter, act 1, 8 of 8 objectives covered
- Underdark: The Adamantine Forge -> UND_AdamantineForge, act 1, 6 of 6 objectives covered
- Underdark: Defeat the Duergar Intruders -> UND_MyconidCircle, act 1, 3 of 3 objectives covered
- Underdark: Cure the Poisoned Gnome -> UND_DuergarPoison, act 1, 3 of 3 objectives covered
- Underdark: Find the Missing Boots -> UND_LoneDuergar, act 1, 3 of 3 objectives covered
- Underdark: Free True Soul Nere -> UND_CaveIn, act 1, 4 of 4 objectives covered
- Underdark: Deliver Nere's Head -> UND_MyconidRevenge, act 1, 5 of 5 objectives covered
- Underdark: Save the Grymforge Gnomes -> UND_GnomeRescue, act 1, 5 of 5 objectives covered
- Underdark: Avenge Glut's Circle -> UND_BroodingSovereign, act 1, 8 of 8 objectives covered
- Githyanki Creche: Steal a Githyanki Egg -> CRE_Hatchery, act 1, 3 of 3 objectives covered
- Githyanki Creche: Find the Blood of Lathander -> CRE_BloodOfLathander, act 1, 3 of 7 objectives covered

In IGN's list but not found by title in the mod's data:

- Main quest: The Scholar (IGN's own page title; no journal quest has this or a close title)

Act 1 quests in the mod's data that IGN's list does not name (side and minor quests, or another title):

- Main Quest: Ask the Goblin Priestess for Help (GLO_Tadpole_SUB_Priestess)
- Main Quest: Follow the Convoy (GLO_Moonrise_SUB_Caravan)
- Main Quest: Rescue the Illithids' Captive (TUT_ShadowheartEscape)
- Main Quest: Travel through the Underdark (GLO_PathToMoonrise_SUB_UnderdarkPath)
- Personal Quest: Discover the Artefact's Secrets (GLO_ArtefactDiscovery)
- Personal Quest: Forging a Heart (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart)
- Personal Quest: The Blade of Frontiers (ORI_Avatar_Wyll)
- Personal Quest: The Githyanki Warrior (ORI_Avatar_Laezel)
- Personal Quest: The Grand Duke (ORI_Avatar_Wyll_SUB_Duke)
- Personal Quest: The Wizard of Waterdeep (ORI_Avatar_Gale)
- Githyanki Crèche: Reclaim the Blue Jay's Nest (CRE_ReclaimTheNest)
- Druids' Grove: Find Doni (DEN_FindingDoni)
- Druids' Grove: Find Your Belongings (DEN_Thieflings)
- Druids' Grove: Kill Kagha (DEN_Conflict_SUB_Murder)
- Druids' Grove: Return the Locket (DEN_RobbedAdventurer)
- Druids' Grove: Save the First Druid (DEN_Conflict_SUB_Halsin)
- Underdark: Blind the Absolute (UND_CaveIn_SUB_Eye)
- Underdark: Find Explosives (UND_CaveIn_SUB_Smokepowder)
- Underdark: Get Past the Rubble (UND_AdamantineForge_SUB_Rubble)
- Underdark: Help the Spirit of the Amulet (UND_MonkAmulet)
- Nautiloid Crash Region: Destroy the Ancient Tome (FOR_DangerousBook_SUB_EvilTome)
- Nautiloid Crash Region: Free the Artist (GLO_DoubtingArtist)
- Companions: The Blade of Frontiers (ORI_COM_Wyll)
- Companions: The Githyanki Warrior (ORI_COM_Laezel)
- Companions: The Grand Duke (ORI_COM_Wyll_SUB_Duke)
- Companions: The Hellion's Heart (ORI_COM_Karlach_SUB_ForgingOfTheHeart)
- Companions: The Wizard of Waterdeep (ORI_COM_Gale)
