# Harm, traps and hazards out of a fight, the way back

Moved word for word from NOTEBOOK.md on 2026-12-16 (the notebook split); the dates in the lines are when each was written. The summary and the index of notes are in NOTEBOOK.md; design docs for players and developers stay in docs/.

- 2026-12-01 night, the party died in a cave (read 2026-12-02 from combat-trace.txt, the
  journal, rooms and portal data). The door at (171.6, 21.3, 425.2) near the goblin-village
  rooms is a portal into region 23 of WLD_Main_A, arrival (-427.6, 21.4, -234.1); the way back
  is the stone sliding door (DOOR_Druid_Sliding_Stone_A, d03fc0d8) at (-421.0, 22.1, -235.7),
  8 m from the arrival point. The scanner lost it because V lists only exits of the cursor's
  room and the player's config has rememberSeen=false, so a door out of sight is dropped. The
  player then went to camp and back (t+37119..37565). Death: a server walk to "unexplored, room
  963, narrow passage" (t+37791) ran into a fire trap; Perception success and Tav's remark
  (text only) at t+37796, then "Статуя стража" shot the whole party every ~3.6 s for 25 s
  until all died. Nothing was spoken: readLog speaks the combat log only in a fight, and a trap
  is no fight. No walk checks hazards or stops on damage. The earlier "lost health in
  dangerous zones" left no trace (combat-trace.txt keeps only the last load).
- 2026-12-02, fixes for the cave (offline tests only, installed with `just install`, not yet
  heard): out of a fight the party's health is watched (members within 40 m) and a volley is
  said at once, interrupting: "Ходьба остановлена. Тав: минус 7, здоровье 5 из 12. Источник:
  <name>, <bearing>, <distance>" (source = the scanner item whose name the attacker's log line
  begins with; else the raw line). Statuses, "при смерти" and deaths of the party are said once
  per 8 s; a party check out of a fight and the remark within 3 s after it are said (log entry
  types now come with each line). A walk the mod started is stopped by harm, a check, or a
  newly listed trap within 20 m ("Ловушка: ..."); a walk begun within 10 s of harm is the
  player getting away and is not stopped. A route through a hazardous surface says "на пути:
  <surface>, через N"; stepping into one says "Вы стоите в опасной зоне: <surface>". Doors and
  exits are remembered even with rememberSeen off. A jump over 15 m onto a portal's far end
  saves the way back (A11y/way-back.json, per level); V lists it as "путь, которым вы пришли"
  wherever the cursor is, plus portal doors the party has seen within range ("ведёт из этой
  части местности"). Open: whether the guardian statue is in the scanner at all (if not, the
  source is said as the raw log line), and whether a hidden trap is listed before detection.
