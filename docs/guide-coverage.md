# Quest helper coverage

For Claude only: this report names every quest and objective of the game. Do not read it to the player.

Made 2026-11-30 19:06 by tools/guide-coverage.ps1. An objective is covered when the helper has at least one
target for it: the journal's own map marker, or an object the story scripts name for one of its steps
(not "defeat" steps, which the helper never offers). Story items are found live and are not counted.
Quests in the hidden "booster" sections are not in the journal and are left out.

## Coverage by act

- Act 1: 66 quests, 587 objectives, covered 417 (71%): marker only 374, script only 14, both 29; no source 170
- Act 2: 30 quests, 223 objectives, covered 152 (68%): marker only 128, script only 18, both 6; no source 71
- Act 3: 45 quests, 322 objectives, covered 215 (67%): marker only 187, script only 9, both 19; no source 107
- Act unknown: 18 quests, 30 objectives, covered 3 (10%): marker only 0, script only 3, both 0; no source 27
- All acts: 1162 objectives, covered 787 (68%)

## Act 1: objectives with no source

### Main Quest

- Ask the Goblin Priestess for Help (GLO_Tadpole_SUB_Priestess): 3 of 3 objectives covered
- Escape the Nautiloid (TUT_NautiloidEscape): 3 of 3 objectives covered
- Find the Githyanki Crèche (GLO_Tadpole_SUB_Creche): 11 of 14 objectives covered
  - Find the Githyanki Crèche. (GLO_Tadpole_SUB_Creche_FindCreche)
  - Find a Githyanki Crèche. (GLO_Tadpole_SUB_Creche_FindCrecheEarly)
  - Search the Githyanki Crèche. (GLO_Tadpole_SUB_Creche_SearchCreche)
- Follow the Convoy (GLO_Moonrise_SUB_Caravan): 8 of 10 objectives covered
  - Find the guide. (GLO_Moonrise_SUB_Caravan_FindCaravan)
  - Find the cultist camp. (GLO_Moonrise_SUB_Caravan_MeetTheDrider)
- Get Help from Auntie Ethel (GLO_Tadpole_SUB_Hag): 1 of 1 objectives covered
- Get Help from Healer Nettie (GLO_Tadpole_SUB_Apprentice): 3 of 4 objectives covered
  - Find an antidote for the poison. (GLO_Tadpole_SUB_Apprentice_CurePoison)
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
- Travel through the Underdark (GLO_PathToMoonrise_SUB_UnderdarkPath): 4 of 6 objectives covered
  - Explore the Underdark. (GLO_PathToMoonrise_SUB_UnderdarkPath_ExploreUnderdark)
  - Find the secret entrance to the Underdark. (GLO_PathToMoonrise_SUB_UnderdarkPath_FindEntrance)

### Personal Quest

- Discover the Artefact's Secrets (GLO_ArtefactDiscovery): 7 of 11 objectives covered
  - Find the Githyanki Crèche. (GLO_ArtefactDiscovery_AtGithChokepoint)
  - Defeat the inquisitor in the Githyanki Crèche. (GLO_ArtefactDiscovery_DefeatInquisitor)
  - Find out more about the artefact. (GLO_ArtefactDiscovery_ReceivedArtefact)
  - Find the captain of the Githyanki Crèche. (GLO_ArtefactDiscovery_ToCaptainsQuarters)
- Forging a Heart (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart): 14 of 19 objectives covered
  - Meet Dammon on the road ahead. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act2)
  - Find Dammon. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act3)
  - Meet Dammon on the road ahead. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_WaitForDammon)
  - Let Dammon sleep on an idea. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act2)
  - Let Dammon sleep on an idea. (ORI_Avatar_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act3)
- The Blade of Frontiers (ORI_Avatar_Wyll): 12 of 19 objectives covered
  - Rest at camp. (ORI_Avatar_Wyll_ConfrontKarlach)
  - Continue your travels. (ORI_Avatar_Wyll_FlorrickFight)
  - Read The Legend of Ansur. (ORI_Avatar_Wyll_FlorrickFightBook)
  - Rest at camp. Your patron will want to have words. (ORI_Avatar_Wyll_MizorasJudgement)
  - Continue your travels. (ORI_Avatar_Wyll_SearchRescueRavengard)
  - Find the way to Ansur. (ORI_Avatar_Wyll_WyrmwayDragon)
  - Rest at camp and consider your next steps. (ORI_Avatar_Wyll_WyrmwayWyll)
- The Githyanki Warrior (ORI_Avatar_Laezel): 23 of 35 objectives covered
  - Search the Sword Coast for signs of a Githyanki Crèche. (ORI_Avatar_Laezel_ContinueSearch)
  - Continue your travels. (ORI_Avatar_Laezel_ContinueTravels)
  - Deal with the Absolute threat at Moonrise Towers. (ORI_Avatar_Laezel_DealWithAbsolute)
  - Search the Sword Coast for signs of a Githyanki Crèche. (ORI_Avatar_Laezel_FindACreche)
  - Find Zorru. (ORI_Avatar_Laezel_FindZorru)
  - Defeat the Netherbrain. (ORI_Avatar_Laezel_FinishBrainBattle)
  - Find another way to free Orpheus from his domed prison. (ORI_Avatar_Laezel_GetKeyToOrpheus)
  - Retrieve the Orphic Hammer from the House of Hope. (ORI_Avatar_Laezel_GetOrphicHammer)
  - Approach Orpheus in the Astral Prism. (ORI_Avatar_Laezel_ReachAndDealWithOrpheus)
  - Find a way to free Orpheus from his domed prison. (ORI_Avatar_Laezel_RemoveOrpheusPrison)
  - Continue to search for a Githyanki Crèche. (ORI_Avatar_Laezel_SearchForCluesForACreche)
  - Travel to Baldur's Gate. (ORI_Avatar_Laezel_TravelToBG)
- The Grand Duke (ORI_Avatar_Wyll_SUB_Duke): 6 of 13 objectives covered
  - Search for Grand Duke Ravengard in the city. (ORI_Avatar_Wyll_SUB_Duke_BeforeMizora)
  - Lead Ravengard to safety. (ORI_Avatar_Wyll_SUB_Duke_EscortIRN)
  - Search for Grand Duke Ravengard in the city. (ORI_Avatar_Wyll_SUB_Duke_FindIRN)
  - Rest in camp. (ORI_Avatar_Wyll_SUB_Duke_FoundDeadInIRN)
  - Pursue Ravengard's captors to Baldur's Gate. (ORI_Avatar_Wyll_SUB_Duke_Pursue)
  - Rescue Grand Duke Ravengard. (ORI_Avatar_Wyll_SUB_Duke_RescueIRN)
  - Search for Grand Duke Ravengard. (ORI_Avatar_Wyll_SUB_Duke_Search)
- The Wizard of Waterdeep (ORI_Avatar_Gale): 8 of 16 objectives covered
  - Claim the Crown of Karsus. (ORI_Avatar_Gale_Finale)
  - Face the Elder Brain. (ORI_Avatar_Gale_Finale_NoBook)
  - Find the Heart of the Absolute (ORI_Avatar_Gale_FindHeart)
  - Stabilise the orb by consuming magical items. (ORI_Avatar_Gale_Hunt)
  - Face the Elder Brain. (ORI_Avatar_Gale_ReadNotes)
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
- Steal a Githyanki Egg (CRE_Hatchery): 2 of 3 objectives covered
  - Search the Githyanki Crèche for an egg. (CRE_Hatchery_SearchCreche)

### Druids' Grove

- Defeat the Goblins (DEN_Conflict_SUB_Goblin): 7 of 7 objectives covered
- Find Doni (DEN_FindingDoni): 2 of 2 objectives covered
- Find Your Belongings (DEN_Thieflings): 4 of 4 objectives covered
- Investigate Kagha (DEN_Conflict_SUB_Ritual): 4 of 5 objectives covered
  - Fight the Shadow Druids. (DEN_Conflict_SUB_Ritual_FightSD)
- Investigate the Beach (DEN_HarpyMeal): 6 of 6 objectives covered
- Kill Kagha (DEN_Conflict_SUB_Murder): 2 of 3 objectives covered
  - Fight the druids. (DEN_Conflict_SUB_Murder_Fight)
- Raid the Emerald Grove (DEN_Conflict_SUB_AoD): 12 of 13 objectives covered
  - Prepare to raid the Grove. (DEN_Conflict_SUB_AoD_Rest)
- Rescue Volo (DEN_VoloAdventure): 1 of 2 objectives covered
  - Return to camp. (DEN_VoloAdventure_Meet)
- Return the Locket (DEN_RobbedAdventurer): 2 of 2 objectives covered
- Save Arabella (DEN_SnakeCourt): 4 of 4 objectives covered
- Save the First Druid (DEN_Conflict_SUB_Halsin): 8 of 9 objectives covered
  - Find the druid Halsin. (DEN_Conflict_SUB_Halsin_Learn_OUTDATED)
- Save the Goblin Sazza (DEN_CapturedGoblin): 5 of 5 objectives covered
- Save the Refugees (DEN_Conflict): 9 of 15 objectives covered
  - Celebrate at camp. (DEN_Conflict_CelebrateTieflings)
  - Destroy the Emerald Grove. (DEN_Conflict_DestroyGrove)
  - Make the tieflings leave. (DEN_Conflict_ForceTieflingsOut)
  - Help the Emerald Grove. (DEN_Conflict_HelpGrove)
  - Help the tieflings leave. (DEN_Conflict_HelpTieflings)
  - End the conflict. (DEN_Conflict_ResolveConflict)
- Steal the Sacred Idol (DEN_IdolTheft): 2 of 6 objectives covered
  - Defend the Emerald Grove from the goblin attack. (DEN_IdolTheft_CompleteRaid)
  - Fight the druids. (DEN_IdolTheft_FightDruids)
  - Give the Idol of Silvanus to Mol. (DEN_IdolTheft_GiveIdolAfterRaid)
  - Find Mol in Baldur's Gate. (DEN_IdolTheft_ReturnForReward)

### Underdark

- Avenge Glut's Circle (UND_BroodingSovereign): 8 of 8 objectives covered
- Blind the Absolute (UND_CaveIn_SUB_Eye): 1 of 1 objectives covered
- Cure the Poisoned Gnome (UND_DuergarPoison): 2 of 3 objectives covered
  - Find a cure for Thulla. (UND_DuergarPoison_FindCure)
- Defeat the Duergar Intruders (UND_MyconidCircle): 3 of 3 objectives covered
- Deliver Nere's Head (UND_MyconidRevenge): 5 of 5 objectives covered
- Find Explosives (UND_CaveIn_SUB_Smokepowder): 2 of 5 objectives covered
  - Find smokepowder. (UND_CaveIn_SUB_Smokepowder_FindSmokepowder)
  - Keep searching for explosives. (UND_CaveIn_SUB_Smokepowder_SearchMore)
  - Try to clear the cave-in. (UND_CaveIn_SUB_Smokepowder_TryPowder)
- Find the Missing Boots (UND_LoneDuergar): 3 of 3 objectives covered
- Find the Mushroom Picker (UND_MushroomHunter): 8 of 8 objectives covered
- Free True Soul Nere (UND_CaveIn): 3 of 4 objectives covered
  - Defeat the mutinous duergar. (UND_CaveIn_KillDuergar)
- Get Past the Rubble (UND_AdamantineForge_SUB_Rubble): 1 of 1 objectives covered
- Help the Spirit of the Amulet (UND_MonkAmulet): 2 of 5 objectives covered
  - Find out what the spirit of the amulet wants. (UND_MonkAmulet_GetAmuletQuest)
  - Find Shirra Clarwen. (UND_MonkAmulet_Reunion)
  - Travel to Wyrm's Crossing. (UND_MonkAmulet_TravelToBG)
- Save the Grymforge Gnomes (UND_GnomeRescue): 3 of 5 objectives covered
  - Defeat the cultists. (UND_GnomeRescue_DefeatCultists)
  - Defeat the Duergar. (UND_GnomeRescue_DefeatMutineers)
- The Adamantine Forge (UND_AdamantineForge): 4 of 6 objectives covered
  - Find the Adamantine Forge. (UND_AdamantineForge_FindForge)
  - Learn more about the Adamantine Forge. (UND_AdamantineForge_LearnAdamantineForge)

### Nautiloid Crash Region

- Destroy the Ancient Tome (FOR_DangerousBook_SUB_EvilTome): 0 of 1 objectives covered, act from section
  - Destroy the book. (FOR_DangerousBook_SUB_EvilTome_DestroyTome)
- Explore the Ruins (CHA_Chapel): 5 of 5 objectives covered
- Find the Missing Shipment (PLA_ZhentShipment): 14 of 14 objectives covered
- Find the Nightsong (SHA_Nightsong): 15 of 20 objectives covered
  - Enter the secret passage. (SHA_Nightsong_EnterTemple)
  - Explore the Underdark. (SHA_Nightsong_EnterUnderdark)
  - Find the Nightsong. (SHA_Nightsong_Mausoleum)
  - Retrieve the Nightsong from the Gauntlet of Shar. (SHA_Nightsong_SharTemple)
  - Decide what to do about Nightsong and Lorroakan. (SHA_Nightsong_SorcerousSundries)
- Finish the Masterwork Weapon (FOR_IncompleteMasterwork): 2 of 4 objectives covered
  - Find the blueprints. (FOR_IncompleteMasterwork_FindPlans)
  - Find a Sussur Tree. (FOR_IncompleteMasterwork_FindSussurBark)
- Free Lae'zel (CHA_LaezelRecruit): 6 of 9 objectives covered
  - Defeat the tieflings.  (CHA_LaezelRecruit_KillTieflings)
  - Resolve the conflict. (CHA_LaezelRecruit_Resolve)
  - Wait for the tieflings to open the cage. (CHA_LaezelRecruit_Wait)
- Free the Artist (GLO_DoubtingArtist): 14 of 16 objectives covered
  - Help Mystic Carrion in exchange for the means to exorcise the spirit from Oskar. (GLO_DoubtingArtist_HelpCarrion)
  - Look for Oskar in Baldur's Gate. (GLO_DoubtingArtist_ZhentDungeon_GoToBG)
- Hunt the Devil (PLA_PaladinsOfTyr): 8 of 8 objectives covered
- Rescue the Gnome (FOR_UnfortunateGnome): 5 of 5 objectives covered
- Rescue the Grand Duke (PLA_GrandDukeRescue): 9 of 15 objectives covered
  - Search for Grand Duke Ravengard. (PLA_GrandDukeRescue_FindIRN)
  - Take a long rest in camp. (PLA_GrandDukeRescue_FoundDeadInIRN)
  - Pursue Ravengard's captors to Baldur's Gate. (PLA_GrandDukeRescue_PursueGrandDuke)
  - Search for Grand Duke Ravengard. (PLA_GrandDukeRescue_RescueIRN)
  - Search for Grand Duke Ravengard. (PLA_GrandDukeRescue_SearchBeforeMizora)
  - Search for Grand Duke Ravengard. (PLA_GrandDukeRescue_SearchGrandDuke)
- Rescue the Trapped Man (PLA_StuckHalfElf): 7 of 9 objectives covered
  - Get Benryn to safety. (PLA_StuckHalfElf_Freed1)
  - Find Miri. (PLA_StuckHalfElf_LearnedWife)
- Save Mayrina (HAG_HagSpawn): 5 of 8 objectives covered
  - Slay Connor. (HAG_HagSpawn_FightJake)
  - Rescue Mayrina.  (HAG_HagSpawn_RescueMayrina)
  - Decide Connor's fate. (HAG_HagSpawn_Resurrected)
- Search the Cellar (FOR_DangerousBook): 2 of 6 objectives covered
  - Find the necromancer's book. (FOR_DangerousBook_FindTome)
  - Search the city for a way to finish the Necromancy of Thay. (FOR_DangerousBook_ReachedBG)
  - Investigate the cellar. (FOR_DangerousBook_SearchLab)
  - Find a way to finish the Necromancy of Thay. (FOR_DangerousBook_UnlockLastPage)
- Unlock the Ancient Tome (FOR_DangerousBook_SUB_UseTome): 9 of 10 objectives covered
  - Find a way to finish The Necromancy of Thay. (FOR_DangerousBook_SUB_UseTome_FindKey)

### Companions

- The Blade of Frontiers (ORI_COM_Wyll): 13 of 20 objectives covered
  - Continue to travel with Wyll and Karlach. (ORI_COM_Wyll_ConfrontKarlach)
  - Continue onward with Wyll. (ORI_COM_Wyll_FlorrickFight)
  - Rest at camp. (ORI_COM_Wyll_MizorasJudgement)
  - Talk to Wyll about Karlach. (ORI_COM_Wyll_PostKarlach)
  - Continue forth with Wyll. (ORI_COM_Wyll_SearchRescueRavengard)
  - Find the way to Ansur. (ORI_COM_Wyll_WyrmwayDragon)
  - Talk to Wyll. (ORI_COM_Wyll_WyrmwayWyll)
- The Githyanki Warrior (ORI_COM_Laezel): 31 of 54 objectives covered
  - Search the Sword Coast for signs of a Githyanki Crèche. (ORI_COM_Laezel_ContinueCrecheSearch)
  - Deal with the Absolute threat at Moonrise Towers. (ORI_COM_Laezel_DealWithAbsolute)
  - Approach Orpheus in the Astral Prism. (ORI_COM_Laezel_DealWithOrpheus)
  - Find a way to free Orpheus from his domed prison. (ORI_COM_Laezel_FindCluesAboutOrphicHammer)
  - Break Orpheus' chains. (ORI_COM_Laezel_FindKeyToOrpheus)
  - Find Zorru. (ORI_COM_Laezel_FindZorru)
  - Defeat the Netherbrain. (ORI_COM_Laezel_FinishBattle)
  - Retrieve the Orphic Hammer from the House of Hope. (ORI_COM_Laezel_GetOrphicHammer)
  - Give Lae'zel time to think. (ORI_COM_Laezel_GiveTime)
  - Tell Lae'zel we found the Githyanki Crèche. (ORI_COM_Laezel_GoBackToMountainpass)
  - Help Lae'zel find a Githyanki Crèche. (ORI_COM_Laezel_HelpFindCreche)
  - Continue searching for a Githyanki Crèche near the mountain pass in the northwest. (ORI_COM_Laezel_HelpFindCrecheLocation)
  - Help Lae'zel regain Vlaakith's favour. (ORI_COM_Laezel_MakeUpToVlaakith)
  - Search for Lae'zel. (ORI_COM_Laezel_MissingAtMountainpass)
  - Talk to Lae'zel about her business at the Githyanki Crèche. (ORI_COM_Laezel_PointOfNoReturnNoCreche)
  - Speak to Lae'zel about the events at the Githyanki Crèche. (ORI_COM_Laezel_TalkToLaezelAboutBetrayal)
  - Talk to Lae'zel about Orpheus. (ORI_COM_Laezel_TalkToLaezelAboutOrpheus)
  - Talk to Lae'zel. (ORI_COM_Laezel_TalkToLaezelAboutWhatsNext)
  - Talk to Lae'zel about the Orphic Hammer. (ORI_COM_Laezel_TalkToLaezelAfterGettingOrphicHammerFromHoH)
  - Talk to Lae'zel about Raphael's deal. (ORI_COM_Laezel_TalkToLaezelAfterRaphael)
  - Speak to Lae'zel about the incident with the zaith'isk. (ORI_COM_Laezel_TalkToLaezelAfterZaithisk)
  - Travel to Baldur's Gate. (ORI_COM_Laezel_TravelToBaldursGate)
  - Continue to fight the threat of the Absolute. (ORI_COM_Laezel_UnableToFinishCreche)
- The Grand Duke (ORI_COM_Wyll_SUB_Duke): 6 of 13 objectives covered
  - Search for Grand Duke Ravengard in the city. (ORI_COM_Wyll_SUB_Duke_BeforeMizora)
  - Lead Ravengard to safety. (ORI_COM_Wyll_SUB_Duke_EscortIRN)
  - Search for Grand Duke Ravengard in the city. (ORI_COM_Wyll_SUB_Duke_FindIRN)
  - Take a long rest in camp. (ORI_COM_Wyll_SUB_Duke_FoundDeadInIRN)
  - Pursue Ravengard's captors to Baldur's Gate. (ORI_COM_Wyll_SUB_Duke_Pursue)
  - Rescue Grand Duke Ravengard. (ORI_COM_Wyll_SUB_Duke_RescueIRN)
  - Search for Grand Duke Ravengard. (ORI_COM_Wyll_SUB_Duke_Search)
- The Hellion's Heart (ORI_COM_Karlach_SUB_ForgingOfTheHeart): 15 of 21 objectives covered
  - Meet Dammon on the road ahead. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act2)
  - Find Dammon. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_FindDammon_Act3)
  - Find an infernal mechanic. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_FindMechanic)
  - Let Dammon sleep on a solution. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_WaitForDammon)
  - Let Dammon sleep on a solution. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act2)
  - Let Dammon sleep on a solution. (ORI_COM_Karlach_SUB_ForgingOfTheHeart_WaitForDammon_Act3)
- The Wizard of Waterdeep (ORI_COM_Gale): 7 of 16 objectives covered
  - Seek another means of defeating the elder brain. (ORI_COM_Gale_DiscussHeart)
  - Claim the Crown of Karsus. (ORI_COM_Gale_Finale)
  - Find 'The Annals of Karsus' in the Sorcerous Sundries vaults. (ORI_COM_Gale_FindBook3)
  - Destroy the Heart of the Absolute. (ORI_COM_Gale_FindHeart)
  - Treat Gale's condition. (ORI_COM_Gale_Hunt)
  - Prepare for Gale to request a magic item. (ORI_COM_Gale_Prepare)
  - Reforge the Crown. (ORI_COM_Gale_ReadNotes)
  - Continue your journey. (ORI_COM_Gale_Sate)
  - Continue travelling with Gale. (ORI_COM_Gale_Travel)

## Act 2: objectives with no source

### Main Quest

- Defeat Ketheric Thorm (MOO_EndKetheric): 3 of 5 objectives covered
  - Escape Balthazar's lab. (MOO_EndKetheric_BalthazarLab)
  - Search the Colony for Ketheric. (MOO_EndKetheric_FindKetheric)
- Find Ketheric Thorm's Relic (GLO_Moonrise_SUB_Relic): 15 of 16 objectives covered
  - Follow the secret passage. (GLO_Moonrise_SUB_Relic_SearchTemple)
- Get Gortash's Netherstone (WYR_GetGortashGem): 8 of 9 objectives covered
  - Consider Gortash's bargain. (WYR_GetGortashGem_DecideBargain)
- Get Orin's Netherstone (LOW_FindBhaalTemple): 6 of 8 objectives covered
  - Search Baldur's Gate for Orin. (GLO_Orin_ContolGem_FindOrin)
  - Find and gain access to the Temple of Bhaal. (LOW_FindBhaalTemple_Start)
- Seek Protection from the Shadow Curse (GLO_Moonrise_SUB_Shadowcurse): 15 of 21 objectives covered
  - Find protection from the shadow curse. (GLO_Moonrise_SUB_Shadowcurse_FindAnotherProtection)
  - Find protection from the shadow curse. (GLO_Moonrise_SUB_Shadowcurse_FindAnotherWay)
  - Find a Moonlantern. (GLO_Moonrise_SUB_Shadowcurse_FindNewLantern)
  - Find a way to protect yourself from the curse. (GLO_Moonrise_SUB_Shadowcurse_FindProtection)
  - Find stronger protection from the shadow curse. (GLO_Moonrise_SUB_Shadowcurse_GetPermaProtection)
  - Speak to the Harpers. (GLO_Moonrise_SUB_Shadowcurse_TalkToHarpers)

### Personal Quest

- Call of the Blood (ORI_Avatar_Astarion): 4 of 9 objectives covered
  - Find Cazador Szarr. (ORI_Avatar_Astarion_FindCazador)
  - Seek Raphael. (ORI_Avatar_Astarion_FindRaphael)
  - Await the secrets of the scars. (ORI_Avatar_Astarion_FindRaphaelAgain)
  - Face your hunger. (ORI_Avatar_Astarion_Travel)
  - Wait... (ORI_Avatar_Astarion_WaitRaphael)
- Help Your Protector (INT_HelpDaisy): 4 of 5 objectives covered
  - Defeat the gish'ra. (INT_EmperorRevealed_DieMindflayer)
- The Chosen of Shar (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar): 4 of 9 objectives covered
  - Complete the trials of Shar. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_CompleteTrials)
  - Proceed with the trials of Shar. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_CompleteTrialsSpearFound)
  - Approach the Inner Sanctum. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_CompletedTrials)
  - Explore the Gauntlet of Shar. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_ExploreTemple)
  - Find the lair of the Dark Justiciars. (ORI_Avatar_ShadowHeart_SUB_ChosenOfShar_FindLair)
- The Urge (ORI_Avatar_DarkUrge): 5 of 16 objectives covered
  - Who am I? I can choose... (ORI_Avatar_DarkUrge_BhaalResisted)
  - DESTROY THE GATE IN BHAAL'S NAME! (ORI_Avatar_DarkUrge_BhaalWon)
  - Trust the Butler. (ORI_Avatar_DarkUrge_ButlerAppearance)
  - Go on! Kill another one! (ORI_Avatar_DarkUrge_ExperiencedUrges)
  - Stop resisting the Urge! (ORI_Avatar_DarkUrge_ExperiencedUrgesResisted)
  - What happened to Alfira? (ORI_Avatar_DarkUrge_FailedKillAlfira)
  - What happened to Quil? (ORI_Avatar_DarkUrge_FailedKillQuil)
  - Follow your dreams! (ORI_Avatar_DarkUrge_FirstDream)
  - Get over it! Spill more blood! (ORI_Avatar_DarkUrge_KilledAlfira)
  - Reflect on your misbehaviour. (ORI_Avatar_DarkUrge_SparedIsobel)
  - Be yourself! Think dirty thoughts! (ORI_Avatar_DarkUrge_Start)

### Shadow-Cursed Lands

- Break Yurgir's Contract (SHA_OldEnemy_SUB_BreakContract): 2 of 3 objectives covered
  - Investigate the Gauntlet of Shar for clues. (SHA_OldEnemy_SUB_BreakContract_EndContract)
- Find Arabella's Parents (TWN_FindArabellasParents): 2 of 5 objectives covered, act from section
  - Speak to Arabella. (TWN_FindArabellasParents_BodiesStart)
  - Tell Arabella about her parents. (TWN_FindArabellasParents_FoundBodies)
  - Search for Arabella's parents. (TWN_FindArabellasParents_Start)
- Find Mol (LOW_FindMol): 1 of 6 objectives covered
  - Find Mol in Baldur's Gate. (LOW_FindMol_MolContract)
  - Keep an eye out for Mol. (LOW_FindMol_MolDisappeared)
  - Search for Mol in the Mind Flayer Colony. (LOW_FindMol_MolDisappearedInColony)
  - Search for Mol in Baldur's Gate. (LOW_FindMol_MolInBaldursGate)
  - Search for Mol in Moonrise Towers. (LOW_FindMol_MolNotInColony)
- Find Zevlor (COL_FindZevlor): 2 of 3 objectives covered
  - Find Zevlor. (COL_FindZevlor_Find)
- Kill Raphael's Old Enemy (SHA_OldEnemy): 0 of 1 objectives covered, act from section
  - Deal with Raphael's Old Enemy (SHA_OldEnemy_EnemyDealWith )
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
- Wake Up Art Cullagh (SCL_CursedFist): 3 of 5 objectives covered
  - Find some clues about Art. (SCL_CursedFist_MetArt)
  - Wake Art Cullagh. (SCL_CursedFist_WakeArt)

### Companions

- The Chosen of Shar (ORI_COM_ShadowHeart_SUB_Justiciar): 4 of 11 objectives covered
  - Complete the trials of Shar. (ORI_COM_Shadowheart_SUB_Justiciar_CompleteTrials)
  - Proceed with the trials of Shar. (ORI_COM_Shadowheart_SUB_Justiciar_CompleteTrialsSpearFound)
  - Venture into the Inner Sanctum. (ORI_COM_Shadowheart_SUB_Justiciar_CompletedTrials)
  - Explore the Gauntlet of Shar. (ORI_COM_Shadowheart_SUB_Justiciar_ExploreTemple)
  - Find the Dark Justiciar's lair. (ORI_COM_Shadowheart_SUB_Justiciar_SearchLair)
  - Explore Grymforge. (ORI_COM_Shadowheart_Sub_Justiciar_ExploreGrymforge)
  - Reach the ancient temple. (ORI_COM_Shadowheart_Sub_Justiciar_ReachTemple)
- The High Harper (ORI_HighHarper): 14 of 16 objectives covered
  - Find Minsc. (ORI_HighHarper_JaheiraGivesQuest)
  - Confront Minsc. (ORI_HighHarper_TakeOutMinsc)
- The Pale Elf (ORI_COM_Astarion): 5 of 11 objectives covered
  - ORI_COM_Astarion_EscapeFromKennel (ORI_COM_Astarion_EscapeFromKennel)
  - Locate and investigate Cazador's lair. (ORI_COM_Astarion_FindCazador)
  - Seek out the devil Raphael. (ORI_COM_Astarion_FindRaphael)
  - Find Raphael in the shadow-cursed lands. (ORI_COM_Astarion_FindRaphaelAgain)
  - Continue travelling with Astarion. (ORI_COM_Astarion_Travel)
  - Await Raphael's next appearance. (ORI_COM_Astarion_WaitRaphael)

## Act 3: objectives with no source

### Main Quest

- Confront the Elder Brain (GLO_DealWithTheBrain): 7 of 11 objectives covered
  - Obtain the three Netherstones. (GLO_DealWithTheBrain_FindNetherStones)
  - Get a mind flayer on your side. (GLO_DealWithTheBrain_GetMindFlayerSupport)
  - Follow the Chosen to Baldur's Gate. (GLO_DealWithTheBrain_GoToBG)
  - Talk to the Emperor. (GLO_DealWithTheBrain_TalkToEmperor)
- Consider Gortash's Bargain (WYR_GetGortashGem_SUB_Bargain): 1 of 2 objectives covered
  - Get Orin's Netherstone. (WYR_GetGortashGem_SUB_Bargain_KillOrin)
- Disable the Steel Watch (WYR_GetGortashGem_SUB_SteelWatch): 2 of 4 objectives covered
  - Find a way to destroy the Steel Watch Foundry. (WYR_GetGortashGem_SUB_SteelWatch_Investigate)
  - Figure out how to disable the Steel Watch. (WYR_GetGortashGem_SUB_SteelWatch_LearnMore)
- Impress the Murder Tribunal (LOW_FindBhaalTemple_UnholyAssassin): 4 of 5 objectives covered
  - Kill to gain access to the Bhaalist Murder Tribunal. (LOW_FindBhaalTemple_SUB_BecomeUnholyAssassin)
- Investigate the Murders (LOW_FindBhaalTemple_FollowMurders): 9 of 11 objectives covered
  - Follow the bloody trail of murders in Baldur's Gate. (LOW_FindBhaalTemple_SUB_GortashHint)
  - Find the victims on the Bhaalist target list. (LOW_FindBhaalTemple_SUB_StopMurdersList)
- Rescue Orin's Victim (LOW_FindBhaalTemple_SUB_FreeVictim): 4 of 10 objectives covered
  - Submit to the Bhaalist Murder Tribunal. (LOW_FindBhaalTemple_SUB_FreeVictim_AnointAtMurderTribunal)
  - Check up on the victim. (LOW_FindBhaalTemple_SUB_FreeVictim_CheckOnVictim)
  - Take down the Steel Watch. (LOW_FindBhaalTemple_SUB_FreeVictim_FindMessageAfterFoughtSteelWatch)
  - Kill Gortash. (LOW_FindBhaalTemple_SUB_FreeVictim_FindMessageToKillGortash)
  - Find where Orin is keeping her victim. (LOW_FindBhaalTemple_SUB_FreeVictim_RefuseDeal)
  - Save Orin's victim. (LOW_FindBhaalTemple_SUB_FreeVictim_Victim)

### Personal Quest

- Daughter of Darkness (ORI_Avatar_ShadowHeart): 5 of 16 objectives covered
  - Traverse the shadow-cursed lands. (ORI_Avatar_Shadowheart_ClearWay)
  - Defeat Viconia and her followers. (ORI_Avatar_Shadowheart_DefeatViconia)
  - Find a Sharran lookout. (ORI_Avatar_Shadowheart_FindHandler)
  - Learn more of your past from Dame Aylin. (ORI_Avatar_Shadowheart_FindNightsong)
  - Find a way into the Cloister. (ORI_Avatar_Shadowheart_GainCultEntry)
  - Journey to Baldur's Gate. (ORI_Avatar_Shadowheart_GoToBG)
  - Punish Ketheric Thorm for betraying Lady Shar. (ORI_Avatar_Shadowheart_KillKetheric)
  - Purge the heretics. (ORI_Avatar_Shadowheart_PurgeHeretics)
  - Bring the artefact to your Mother Superior in Baldur's Gate. (ORI_Avatar_Shadowheart_ReturnBox)
  - Investigate the ancient temple of Lady Shar. (ORI_Avatar_Shadowheart_SharTemple)
  - Brace yourself for Lady Shar's judgement. (ORI_Avatar_Shadowheart_SharWrath)
- Deal with the Devil (GLO_RaphaelDeal): 4 of 6 objectives covered
  - Decide how to deal with having signed an infernal contract. (GLO_RaphaelDeal_DealWithContract)
  - Defeat Raphael. (GLO_RaphaelDeal_DefeatRaphael)
- Escape the Deal (GLO_RaphaelDeal_SUB_AvoidDeal): 7 of 8 objectives covered
  - Find a way into Raphael's House of Hope. (GLO_RaphaelDeal_SUB_AvoidDeal_FindHouse)
- Free Orpheus (GLO_FreeOrpheus): 9 of 14 objectives covered
  - Wait for the opportunity to free Orpheus. (GLO_FreeOrpheus_AstralPlane)
  - Defeat Raphael. (GLO_FreeOrpheus_DefeatRaphael)
  - Find a way to free Orpheus. (GLO_FreeOrpheus_FindSolution)
  - Free Orpheus. (GLO_FreeOrpheus_FreeOrpheus)
  - Obtain the Orphic Hammer. (GLO_FreeOrpheus_OrphicHammer)
- Help Kith'rak Voss (GLO_HelpVoss): 8 of 10 objectives covered
  - Meet Voss in Baldur's Gate. (GLO_HelpVoss_ReachBG)
  - Retrieve the Orphic Hammer from the House of Hope. (GLO_HelpVoss_RetrieveHammer)
- Servant of None (ORI_Avatar_Karlach): 2 of 8 objectives covered
  - Deal with the paladins. (ORI_Avatar_Karlach_DefeatPaladins)
  - Escape the Hells. (ORI_Avatar_Karlach_EscapeAvernus)
  - Patch up the heart. (ORI_Avatar_Karlach_ExploreSwordCoast)
  - Live free. (ORI_Avatar_Karlach_ExploreSwordCoast_AfterPaladins)
  - Find Gortash. (ORI_Avatar_Karlach_HuntGortash)
  - Save the city. (ORI_Avatar_Karlach_SaveTheCity)

### Baldur's Gate

- Aid the Underduke (LOW_Guildhall): 11 of 15 objectives covered
  - Visit the Guildhall. (LOW_Guildhall_Breadcrumb)
  - Deal with the Stone Lord at the Counting House. (LOW_Guildhall_FindTheStoneLordLair)
  - Help Jaheira find Minsc. (LOW_Guildhall_HelpJaheiraFindMinsc)
  - Search for the Stone Lord. (LOW_Guildhall_JaheiraLeftWhileRescueingMinsc)
- Avenge the Drowned (LOW_AvengeWaveservant): 5 of 6 objectives covered
  - Defeat the Waveservants.  (LOW_AvengeWaveservant_DefeatWaveservants)
- Avenge the Ironhands (LOW_Foundry): 6 of 11 objectives covered
  - Find another way to destroy the Steel Watch Foundry. (LOW_Foundry_Destroy_FindAnotherWay)
  - Speak to Wulbren. (LOW_Foundry_Destroy_Report)
  - Search for the gnomes. (LOW_Foundry_FindGnomes)
  - Follow the gnomes. (LOW_Foundry_FollowGnome)
  - Meet the Ironhand Gnomes in Baldur's Gate. (LOW_Foundry_MeetIronhands)
- Deal with the Gnomes (WYR_GnomeHeads): 3 of 4 objectives covered
  - Find the gnomes' hideout. (WYR_GnomeHeads_FindHideout)
- End Mystic Carrion's Immortality (LOW_PhilgravesMansion_SUB_Immortality): 5 of 8 objectives covered
  - Investigate Mystic Carrion's mansion. (LOW_PhilgravesMansion_SUB_Immortality_FindHisSecrets)
  - Find Mystic Carrion's secret basement. (LOW_PhilgravesMansion_SUB_Immortality_ReachBasement)
  - Find Mystic Carrion's Ancient Lair. (LOW_PhilgravesMansion_SUB_Immortality_ReadBasementBook)
- Feed the Mind Flayer (WYR_Windmill): 1 of 2 objectives covered
  - Kill a humanoid and pick up the body. (WYR_Windmill_FindBody)
- Find Dribbles the Clown (WYR_Clown): 3 of 4 objectives covered
  - Collect Dribbles' body parts. (WYR_Clown_FindParts)
- Find Mystic Carrion's Servant (LOW_PhilgravesMansion): 3 of 5 objectives covered
  - Find Thrumbo for Mystic Carrion. (LOW_PhilgravesMansion_FindThrumbo)
  - Decide Thrumbo's fate. (LOW_PhilgravesMansion_LearnHowToKillCarrion)
- Free Counsellor Florrick (WYR_FreeFlorrick): 3 of 4 objectives covered
  - Find Counsellor Florrick. (WYR_FreeFlorrick_FindFlorrick)
- Help the Devilish Ox (WYR_DevilishOx): 0 of 4 objectives covered, act from section
  - Smuggle the creature into the city. (WYR_DevilishOx_AgreedToHelp)
  - Smuggle the creature into the city. (WYR_DevilishOx_AgreedToHelpAfterDisagree)
  - Defeat the strange creature. (WYR_DevilishOx_DefeatCreature)
  - Help the strange creature. (WYR_DevilishOx_DidntAgreeToHelp)
- Investigate Cazador's Palace (WYR_CazadorPalace): 5 of 8 objectives covered
  - Uncover the secrets of the Szarr Palace. (WYR_CazadorPalace_InvestigateAreaBehindSealedDoor)
  - Investigate Cazador's Dungeon. (WYR_CazadorPalace_InvestigateDungeon)
  - Investigate the Szarr Palace. (WYR_CazadorPalace_InvestigatePalace)
- Investigate the House of Grief (LOW_InvestigateSharrans): 5 of 9 objectives covered
  - Uncover the secret beneath the House of Grief. (LOW_InvestigateSharrans_InvestigateGrotto)
  - Talk to Viconia. (LOW_InvestigateSharrans_ViconiaDeal)
  - Fight Viconia and her Sharran cult. (LOW_InvestigateSharrans_ViconiaFight)
  - Surrender Shadowheart to Viconia. (LOW_InvestigateSharrans_ViconiaPromise)
- Investigate the Suspicious Toys (WYR_Donations): 7 of 11 objectives covered
  - Find and confront the toymaker Arfur Gregorio. (WYR_Donations_FindArfur)
  - Find and confront the toymaker Arfur Gregorio. (WYR_Donations_FindArfurAfter)
  - Find the dangerous toy donations. (WYR_Donations_FindDonations)
  - Find the dangerous toy donator. (WYR_Donations_FindDonator)
- Retrieve Omeluum (LOW_SaveOmeluum): 2 of 3 objectives covered
  - Find Omeluum. (LOW_SaveOmeluum_FindOmeluum)
- Save Hope (LOW_SaveHope): 7 of 9 objectives covered
  - Defeat Raphael. (LOW_SaveHope_DefeatRaphael)
  - Find the way to save Hope. (LOW_SaveHope_FindWay)
- Save the Gondians (LOW_SaveGondians): 11 of 15 objectives covered
  - Save as many hostages as possible. (LOW_SaveGondians_SaveHosages)
  - Protect the Gondians. (LOW_SaveGondians_SecureWorkroom)
  - Check on the survivors. (LOW_SaveGondians_TalktoSurvivors)
  - Save the rest of the Gondians. (LOW_SaveGondians_ZannerDead_SaveSurvivors)
- Solve the Open Hand Temple Murders (WYR_OpenHandMurder): 7 of 8 objectives covered
  - Find the lock to fit the flower key. (WYR_OpenHandMurder_Key)
- Stop the Presses (LOW_StopTheGazette): 3 of 4 objectives covered
  - Check the next edition of the Baldur's Mouth Gazette. (LOW_StopTheGazette_ArticleLoaded)

### Companions

- Daughter of Darkness (ORI_COM_ShadowHeart): 2 of 15 objectives covered
  - Confront Viconia (ORI_COM_Shadowheart_ConfrontViconia)
  - Defeat Viconia and her followers. (ORI_COM_Shadowheart_DefeatViconia)
  - Find a Sharran Lookout. (ORI_COM_Shadowheart_FindHandler)
  - Learn about Shadowheart's past from Dame Aylin. (ORI_COM_Shadowheart_FindNightsong)
  - Find a way into the Cloister. (ORI_COM_Shadowheart_GainCultEntry)
  - Journey to Baldur's Gate. (ORI_COM_Shadowheart_GoToBG)
  - Journey to the House of Grief. (ORI_COM_Shadowheart_GoToHoG)
  - Defeat Ketheric Thorm. (ORI_COM_Shadowheart_KillKetheric)
  - Defeat Viconia and her followers. (ORI_COM_Shadowheart_PurgeHeretics)
  - Help Shadowheart save her parents. (ORI_COM_Shadowheart_SaveParents)
  - Investigate the Gauntlet of Shar. (ORI_COM_Shadowheart_SharTemple)
  - Leave the Shadowfell. (ORI_COM_Shadowheart_SharWrath)
  - Continue travelling with Shadowheart. (ORI_COM_Shadowheart_Travel)
- Our Fiery Friend (ORI_COM_Karlach): 3 of 10 objectives covered
  - Face Lord Gortash. (ORI_COM_Karlach_ConfrontGortash_AfterPrison)
  - Deal with the Paladins of Tyr. (ORI_COM_Karlach_DefeatPaladins)
  - Travel with Karlach. (ORI_COM_Karlach_ExploreSwordCoast)
  - Rescue Karlach. (ORI_COM_Karlach_RescueKarlach)
  - Continue travelling with Karlach. (ORI_COM_Karlach_SaveTheCity)
  - Find safe harbour and speak to Karlach. (ORI_COM_Karlach_SawGortash)
  - Find Lord Gortash. (ORI_COM_Karlach_TrackDownGortash)
- Wyrmway (ORI_COM_Wyll_SUB_Wyrmway): 5 of 6 objectives covered
  - Find the Wyrmway. (ORI_COM_Wyll_SUB_Wyrmway_Find)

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

### Prologue

- %%% EMPTY (HIDDEN_TUT_Boosters): 0 of 1 objectives covered, act from unknown
  - %%% EMPTY (HIDDEN_TUT_Boosters_Objective)

### Personal Quest

- A Familiar Face (ORI_Avatar_ShadowHeart_SUB_OldFriend): 0 of 2 objectives covered, act from unknown
  - Continue your journey. (ORI_Avatar_ShadowHeart_SUB_OldFriend_ContinueJourney)
  - Find your childhood friend. (ORI_Avatar_ShadowHeart_SUB_OldFriend_FindFriend)
- Discover the History of Prince Orpheus (GLO_PrinceOrpheus): 0 of 3 objectives covered, act from unknown
  - Decipher books about Orpheus. (GLO_PrinceOrpheus_DecipherBooks)
  - Discover the fate of Prince Orpheus. (GLO_PrinceOrpheus_DecipheredAllBooks)
  - Discover a method of deciphering the Orpheus texts. (GLO_PrinceOrpheus_DidntDecipher)
- Embrace Your Potential (GLO_UnleashPowers): 0 of 4 objectives covered, act from unknown
  - Harvest the parasite's memories. (GLO_UnleashPowers_Consume)
  - Find more parasites to absorb and grow your power. (GLO_UnleashPowers_FindMoreTadpoles)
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
- In Case of Death... (ORI_COM_Gale_Letter): 0 of 4 objectives covered, act from unknown
  - Follow the projection's instructions. (ORI_COM_Gale_FollowInstruction)
  - Say the mephit's name. (ORI_COM_Gale_NameMephit)
  - Play the correct melody. (ORI_COM_Gale_PlayNotes)
  - Resurrect Gale. (ORI_COM_Gale_Resurrect)
- Proceed without reaching the githyanki créche. (ORI_COM_Laezel_SUB_ProceedWithoutCreche): 0 of 2 objectives covered, act from unknown
  - Forego returning to the créche and confront the threat at Moonrise Towers. (ORI_COM_Laezel_SUB_ProceedWithoutCreche_AfterVisiting)
  - Circumvent the créche and confront the threat at Moonrise Towers. (ORI_COM_Laezel_SUB_ProceedWithoutCreche_BeforeVisiting)

## Act 1 against IGN's walkthrough

Quest titles from tools/data/ign-act1.txt, matched to the game's English quest titles.

Found in the mod's data:

- Prologue: Escape the Nautiloid -> TUT_NautiloidEscape, act 1, 3 of 3 objectives covered
- Main quest: Finding a Cure ~ Find a Cure (close title) -> GLO_Tadpole, act unknown (no marker; spans acts), 1 of 2 objectives covered
- Main quest: Get Help from Healer Nettie -> GLO_Tadpole_SUB_Apprentice, act 1, 3 of 4 objectives covered
- Main quest: Find the Githyanki Creche -> GLO_Tadpole_SUB_Creche, act 1, 11 of 14 objectives covered
- Main quest: Rescuing the Druid Halsin ~ Rescue the Druid Halsin (close title) -> GLO_Tadpole_SUB_Druid, act 1, 10 of 14 objectives covered
- Main quest: Reach Moonrise Towers ~ Infiltrate Moonrise Towers (close title) -> GLO_Moonrise, act 2, 9 of 9 objectives covered
- Main quest: Get Help From Auntie Ethel -> GLO_Tadpole_SUB_Hag, act 1, 1 of 1 objectives covered
- Main quest: Tell Omeluum About the Parasite = Help Omeluum Investigate the Parasite (journal title, IGN words it its own way) -> GLO_Tadpole_SUB_Society, act 1, 5 of 5 objectives covered
- Main quest: Travel to Moonrise Towers (Underdark Route) ~ Travel to Moonrise Towers (close title) -> GLO_PathToMoonrise, act unknown (no marker; spans acts), 1 of 1 objectives covered
- Main quest: Travel to Moonrise Towers (Mountain Pass Route) = Travel through the Mountain Pass (journal title, IGN words it its own way) -> GLO_PathToMoonrise_SUB_MountainPath, act 1, 4 of 6 objectives covered
- Nautiloid Crash Region: Free Lae'zel -> CHA_LaezelRecruit, act 1, 6 of 9 objectives covered
- Nautiloid Crash Region: Explore the Ruins -> CHA_Chapel, act 1, 5 of 5 objectives covered
- Nautiloid Crash Region: Find the Nightsong -> SHA_Nightsong, act 1, 15 of 20 objectives covered
- Nautiloid Crash Region: Save Mayrina -> HAG_HagSpawn, act 1, 5 of 8 objectives covered
- Nautiloid Crash Region: Rescue the Gnome -> FOR_UnfortunateGnome, act 1, 5 of 5 objectives covered
- Nautiloid Crash Region: Search the Cellar -> FOR_DangerousBook, act 1, 2 of 6 objectives covered
- Nautiloid Crash Region: Unlock the Ancient Tome -> FOR_DangerousBook_SUB_UseTome, act 1, 9 of 10 objectives covered
- Nautiloid Crash Region: Finish the Masterwork Weapon -> FOR_IncompleteMasterwork, act 1, 2 of 4 objectives covered
- Nautiloid Crash Region: Hunt the Devil -> PLA_PaladinsOfTyr, act 1, 8 of 8 objectives covered
- Nautiloid Crash Region: Find the Missing Shipment -> PLA_ZhentShipment, act 1, 14 of 14 objectives covered
- Nautiloid Crash Region: Rescue the Trapped Man -> PLA_StuckHalfElf, act 1, 7 of 9 objectives covered
- Nautiloid Crash Region: Rescue the Grand Duke -> PLA_GrandDukeRescue, act 1, 9 of 15 objectives covered
- Druids' Grove: Save the Refugees -> DEN_Conflict, act 1, 9 of 15 objectives covered
- Druids' Grove: Investigate Kagha -> DEN_Conflict_SUB_Ritual, act 1, 4 of 5 objectives covered
- Druids' Grove: Defeat the Goblins -> DEN_Conflict_SUB_Goblin, act 1, 7 of 7 objectives covered
- Druids' Grove: Raid the Emerald Grove -> DEN_Conflict_SUB_AoD, act 1, 12 of 13 objectives covered
- Druids' Grove: Save Arabella -> DEN_SnakeCourt, act 1, 4 of 4 objectives covered
- Druids' Grove: Save the Goblin Sazza -> DEN_CapturedGoblin, act 1, 5 of 5 objectives covered
- Druids' Grove: Investigate the Beach -> DEN_HarpyMeal, act 1, 6 of 6 objectives covered
- Druids' Grove: Steal the Sacred Idol -> DEN_IdolTheft, act 1, 2 of 6 objectives covered
- Druids' Grove: Rescue Volo -> DEN_VoloAdventure, act 1, 1 of 2 objectives covered
- Underdark: Find the Mushroom Picker -> UND_MushroomHunter, act 1, 8 of 8 objectives covered
- Underdark: The Adamantine Forge -> UND_AdamantineForge, act 1, 4 of 6 objectives covered
- Underdark: Defeat the Duergar Intruders -> UND_MyconidCircle, act 1, 3 of 3 objectives covered
- Underdark: Cure the Poisoned Gnome -> UND_DuergarPoison, act 1, 2 of 3 objectives covered
- Underdark: Find the Missing Boots -> UND_LoneDuergar, act 1, 3 of 3 objectives covered
- Underdark: Free True Soul Nere -> UND_CaveIn, act 1, 3 of 4 objectives covered
- Underdark: Deliver Nere's Head -> UND_MyconidRevenge, act 1, 5 of 5 objectives covered
- Underdark: Save the Grymforge Gnomes -> UND_GnomeRescue, act 1, 3 of 5 objectives covered
- Underdark: Avenge Glut's Circle -> UND_BroodingSovereign, act 1, 8 of 8 objectives covered
- Githyanki Creche: Steal a Githyanki Egg -> CRE_Hatchery, act 1, 2 of 3 objectives covered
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
