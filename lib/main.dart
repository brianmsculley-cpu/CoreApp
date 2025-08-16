import 'package:flutter/material.dart';
import 'dart:math' as math;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

void main() => runApp(const HockeyStatsApp());

class HockeyStatsApp extends StatelessWidget {
  const HockeyStatsApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hockey Stats',
      theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
      home: const HomeTabs(),
    );
  }
}

/* =======================
   TABS: Rink / Roster / Opponents / Season
   ======================= */
class HomeTabs extends StatefulWidget {
  const HomeTabs({super.key});
  @override
  State<HomeTabs> createState() => _HomeTabsState();
}

class _HomeTabsState extends State<HomeTabs> {
  final players = <Player>[];
  final opponents = <Player>[];

  // Season state lives here and is passed into Season tab + Rink tab (for committing)
  final season = SeasonState();

  @override
  void initState() {
    super.initState();
    _loadSavedRosters();
    season.load(); // load current season + games
  }

  Future<void> _loadSavedRosters() async {
    final team = await RosterStorage.loadCurrentTeam();
    final opp = await RosterStorage.loadCurrentOpponents();
    setState(() {
      if (team != null) {
        players
          ..clear()
          ..addAll(team);
      }
      if (opp != null) {
        opponents
          ..clear()
          ..addAll(opp);
      }
      _sortByNumber(players);
      _sortByNumber(opponents);
    });
  }

  void _sortByNumber(List<Player> list) {
    list.sort((a, b) => (int.tryParse(a.number) ?? 0).compareTo(int.tryParse(b.number) ?? 0));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Hockey Stats'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Rink'),
              Tab(text: 'Roster'),
              Tab(text: 'Opponents'),
              Tab(text: 'Season'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            RinkTab(players: players, opponents: opponents, season: season),
            RosterTab(
              players: players,
              onRosterChanged: () async => RosterStorage.saveCurrentTeam(players),
            ),
            OpponentsTab(
              opponents: opponents,
              onTeamNameChanged: (_) {},
              onRosterChanged: () async => RosterStorage.saveCurrentOpponents(opponents),
            ),
            SeasonTab(season: season, getCurrentTeam: () => players),
          ],
        ),
      ),
    );
  }
}

/* =======================
   RINK TAB (Scoreboard + Goal/SOG/PIM/Faceoffs Logging)
   ======================= */
class RinkTab extends StatefulWidget {
  const RinkTab({super.key, required this.players, required this.opponents, required this.season});
  final List<Player> players;
  final List<Player> opponents;
  final SeasonState season;

  @override
  State<RinkTab> createState() => _RinkTabState();
}

class _RinkTabState extends State<RinkTab> {
  // Persisted keys
  static const _kMetaOpponent = 'meta_opponent';
  static const _kMetaTime = 'meta_time';
  static const _kMetaPeriod = 'meta_period';
  static const _kSaMap = 'sa_map_json';
  static const _kGaMap = 'ga_map_json';
  static const _kScoreUs = 'score_us';
  static const _kScoreOpp = 'score_opp';

  final _opponentCtrl = TextEditingController();
  final _gameTimeCtrl = TextEditingController();

  int _period = 1;
  final Map<int, List<ShotPoint>> _shotsByPeriod = {1: [], 2: [], 3: [], 4: []};

  // SA/GA per period (persisted)
  final Map<int, int> _sa = {1: 0, 2: 0, 3: 0, 4: 0};
  final Map<int, int> _ga = {1: 0, 2: 0, 3: 0, 4: 0};

  // Scoreboard
  int _scoreUs = 0;
  int _scoreOpp = 0;

  // Per-game, per-player skater stats accumulator (by jersey number)
  final Map<String, _SkaterBox> _skaters = {};

  List<ShotPoint> get _currentShots => _shotsByPeriod[_period] ?? [];
  int get _saTotal => _sa.values.fold(0, (a, b) => a + b);
  int get _gaTotal => _ga.values.fold(0, (a, b) => a + b);

  @override
  void initState() {
    super.initState();
    _loadAllPersisted();
    _opponentCtrl.addListener(() {
      _saveString(_kMetaOpponent, _opponentCtrl.text);
      setState(() {});
    });
    _gameTimeCtrl.addListener(() {
      _saveString(_kMetaTime, _gameTimeCtrl.text);
      setState(() {});
    });
  }

  @override
  void dispose() {
    _opponentCtrl.dispose();
    _gameTimeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAllPersisted() async {
    final sp = await SharedPreferences.getInstance();
    _opponentCtrl.text = sp.getString(_kMetaOpponent) ?? '';
    _gameTimeCtrl.text = sp.getString(_kMetaTime) ?? '';
    _period = sp.getInt(_kMetaPeriod) ?? 1;

    // SA/GA maps
    final saRaw = sp.getString(_kSaMap);
    final gaRaw = sp.getString(_kGaMap);
    if (saRaw != null && saRaw.isNotEmpty) {
      final Map<String, dynamic> m = jsonDecode(saRaw);
      for (final e in m.entries) {
        final k = int.tryParse(e.key);
        final v = (e.value ?? 0) as int;
        if (k != null && _sa.containsKey(k)) _sa[k] = v;
      }
    }
    if (gaRaw != null && gaRaw.isNotEmpty) {
      final Map<String, dynamic> m = jsonDecode(gaRaw);
      for (final e in m.entries) {
        final k = int.tryParse(e.key);
        final v = (e.value ?? 0) as int;
        if (k != null && _ga.containsKey(k)) _ga[k] = v;
      }
    }

    // Scoreboard
    _scoreUs = sp.getInt(_kScoreUs) ?? 0;
    _scoreOpp = sp.getInt(_kScoreOpp) ?? 0;

    if (mounted) setState(() {});
  }

  Future<void> _saveString(String key, String value) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(key, value);
  }

  Future<void> _saveInt(String key, int value) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(key, value);
  }

  Future<void> _saveCounters() async {
    final sp = await SharedPreferences.getInstance();
    final saEnc = jsonEncode(_sa.map((k, v) => MapEntry(k.toString(), v)));
    final gaEnc = jsonEncode(_ga.map((k, v) => MapEntry(k.toString(), v)));
    await sp.setString(_kSaMap, saEnc);
    await sp.setString(_kGaMap, gaEnc);
  }

  Future<void> _saveScoreboard() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_kScoreUs, _scoreUs);
    await sp.setInt(_kScoreOpp, _scoreOpp);
  }

  // ======================
  // Logging shots from rink taps
  // ======================
  Future<void> _onTapRink(Offset local, Size size) async {
    final nx = (local.dx / size.width).clamp(0.0, 1.0);
    final ny = (local.dy / size.height).clamp(0.0, 1.0);

    String result = 'Saved';
    bool forUs = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log Shot'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: result,
              items: const [
                DropdownMenuItem(value: 'Goal', child: Text('Goal')),
                DropdownMenuItem(value: 'Saved', child: Text('Saved (on goal)')),
                DropdownMenuItem(value: 'Missed', child: Text('Missed')),
                DropdownMenuItem(value: 'Blocked', child: Text('Blocked')),
              ],
              onChanged: (v) => result = v ?? 'Saved',
              decoration: const InputDecoration(labelText: 'Result'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<bool>(
              value: forUs,
              items: const [
                DropdownMenuItem(value: true, child: Text('Us')),
                DropdownMenuItem(value: false, child: Text('Opponent')),
              ],
              onChanged: (v) => forUs = v ?? true,
              decoration: const InputDecoration(labelText: 'For'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );

    if (ok == true) {
      setState(() {
        _currentShots.add(ShotPoint(x: nx, y: ny, result: result, forUs: forUs));
        // SA/GA counters only for opponent shots
        if (!forUs) {
          _sa[_period] = (_sa[_period] ?? 0) + 1;
          if (result == 'Goal') _ga[_period] = (_ga[_period] ?? 0) + 1;
        }
      });

      // If it's our shot and it was on goal (Goal or Saved), collect shooter (+ assists if goal) and location
      if (forUs && (result == 'Goal' || result == 'Saved')) {
        final ev = await _collectShotMeta(needScorerAndAssists: result == 'Goal');
        if (ev != null) {
          // Scoreboard bump if goal
          if (result == 'Goal') {
            setState(() => _scoreUs += 1);
            await _saveScoreboard();
          }

          // Update per-player box
          final b = _skaters.putIfAbsent(ev.shooterNumber, () => _SkaterBox());
          if (result == 'Goal') {
            b.goals += 1;
            // Assists
            if (ev.a1Number != null) {
              _skaters.putIfAbsent(ev.a1Number!, () => _SkaterBox()).assists += 1;
            }
            if (ev.a2Number != null) {
              _skaters.putIfAbsent(ev.a2Number!, () => _SkaterBox()).assists += 1;
            }
          }
          // SOG for both Goal and Saved
          b.sog += 1;

          // Location
          switch (ev.location) {
            case ShotLocation.lowLeft:  b.ll += 1; break;
            case ShotLocation.lowRight: b.lr += 1; break;
            case ShotLocation.highLeft: b.hl += 1; break;
            case ShotLocation.highRight:b.hr += 1; break;
          }

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(
                result == 'Goal'
                  ? 'Goal logged: #${ev.shooterNumber}${ev.shooterName.isNotEmpty ? " ${ev.shooterName}" : ""}'
                    '${ev.a1Number != null ? " (A1 #${ev.a1Number})" : ""}'
                    '${ev.a2Number != null ? " (A2 #${ev.a2Number})" : ""}'
                    ' • ${_locLabel(ev.location)}'
                  : 'Shot on goal: #${ev.shooterNumber}${ev.shooterName.isNotEmpty ? " ${ev.shooterName}" : ""}'
                    ' • ${_locLabel(ev.location)}',
              )),
            );
          }
        }
      }

      // Opponent goal bumps their score
      if (!forUs && result == 'Goal') {
        setState(() => _scoreOpp += 1);
        await _saveScoreboard();
      }

      // Save counters if SA/GA changed
      if (!forUs) await _saveCounters();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Shot saved (P$_period, ${forUs ? "Us" : "Opp"}) – $result')),
      );
    }
  }

  String _locLabel(ShotLocation l) {
    switch (l) {
      case ShotLocation.lowLeft: return 'LL';
      case ShotLocation.lowRight: return 'LR';
      case ShotLocation.highLeft: return 'HL';
      case ShotLocation.highRight: return 'HR';
    }
  }

  Future<_ShotMeta?> _collectShotMeta({required bool needScorerAndAssists}) async {
    if (widget.players.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add players to your roster to tag shooter/assists.')),
        );
      }
      return null;
    }

    String? shooter;
    String? a1;
    String? a2;
    ShotLocation location = ShotLocation.lowLeft;

    return showDialog<_ShotMeta?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(needScorerAndAssists ? 'Goal Details' : 'Shot on Goal Details'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Shooter', border: OutlineInputBorder()),
                  value: shooter,
                  items: widget.players.map((p) => DropdownMenuItem(
                    value: '${p.number}|${p.name}',
                    child: Text('#${p.number}  ${p.name}'),
                  )).toList(),
                  onChanged: (v) => setS(() => shooter = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<ShotLocation>(
                  value: location,
                  decoration: const InputDecoration(labelText: 'Shot Location', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: ShotLocation.lowLeft,  child: Text('Low Left')),
                    DropdownMenuItem(value: ShotLocation.lowRight, child: Text('Low Right')),
                    DropdownMenuItem(value: ShotLocation.highLeft, child: Text('High Left')),
                    DropdownMenuItem(value: ShotLocation.highRight,child: Text('High Right')),
                  ],
                  onChanged: (v) => setS(() => location = v ?? ShotLocation.lowLeft),
                ),
                if (needScorerAndAssists) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Assist 1 (optional)', border: OutlineInputBorder()),
                    value: a1,
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('— None —')),
                      ...widget.players.map((p) => DropdownMenuItem(
                        value: '${p.number}|${p.name}',
                        child: Text('#${p.number}  ${p.name}'),
                      ))
                    ],
                    onChanged: (v) => setS(() => a1 = v),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Assist 2 (optional)', border: OutlineInputBorder()),
                    value: a2,
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('— None —')),
                      ...widget.players.map((p) => DropdownMenuItem(
                        value: '${p.number}|${p.name}',
                        child: Text('#${p.number}  ${p.name}'),
                      ))
                    ],
                    onChanged: (v) => setS(() => a2 = v),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: shooter == null ? null : () {
                final sParts = shooter!.split('|');
                String sNum = sParts[0];
                String sName = sParts.length > 1 ? sParts[1] : '';
                String? a1Num, a2Num, a1Name, a2Name;
                if (a1 != null) {
                  final parts = a1!.split('|'); a1Num = parts[0]; a1Name = parts.length > 1 ? parts[1] : '';
                }
                if (a2 != null) {
                  final parts = a2!.split('|'); a2Num = parts[0]; a2Name = parts.length > 1 ? parts[1] : '';
                }
                Navigator.pop<_ShotMeta>(ctx, _ShotMeta(
                  shooterNumber: sNum,
                  shooterName: sName,
                  a1Number: needScorerAndAssists ? a1Num : null,
                  a1Name: a1Name,
                  a2Number: needScorerAndAssists ? a2Num : null,
                  a2Name: a2Name,
                  location: location,
                ));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _undoLast() async {
    if (_currentShots.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No shots to undo')));
      return;
    }
    setState(() {
      final last = _currentShots.removeLast();
      if (!last.forUs) {
        _sa[_period] = (_sa[_period] ?? 0) > 0 ? (_sa[_period]! - 1) : 0;
        if (last.result == 'Goal') {
          _ga[_period] = (_ga[_period] ?? 0) > 0 ? (_ga[_period]! - 1) : 0;
          if (_scoreOpp > 0) _scoreOpp -= 1;
        }
      } else {
        if (last.result == 'Goal' && _scoreUs > 0) _scoreUs -= 1;
      }
    });
    await _saveCounters();
    await _saveScoreboard();
  }

  Future<void> _clearPeriod() async {
    if (_currentShots.isEmpty && (_sa[_period] ?? 0) == 0 && (_ga[_period] ?? 0) == 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nothing to clear in this period')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Clear P$_period data?'),
        content: const Text('Remove all shots and reset SA/GA for this period. Scoreboard is not reset.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton.tonal(onPressed: () => Navigator.pop(ctx, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _currentShots.clear();
        _sa[_period] = 0;
        _ga[_period] = 0;
      });
      await _saveCounters();
    }
  }

  void _setPeriod(int p) async {
    setState(() => _period = p);
    await _saveInt(_kMetaPeriod, p);
  }

  Future<void> _logPenalty() async {
    if (widget.players.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Add players to your roster first.')));
      return;
    }
    String? who;
    int minutes = 2;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Log Penalty'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Player', border: OutlineInputBorder()),
                  value: who,
                  items: widget.players.map((p) => DropdownMenuItem(
                    value: p.number,
                    child: Text('#${p.number}  ${p.name}'),
                  )).toList(),
                  onChanged: (v) => setS(() => who = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  decoration: const InputDecoration(labelText: 'Minutes', border: OutlineInputBorder()),
                  value: minutes,
                  items: const [
                    DropdownMenuItem(value: 2, child: Text('2')),
                    DropdownMenuItem(value: 4, child: Text('4')),
                    DropdownMenuItem(value: 5, child: Text('5')),
                    DropdownMenuItem(value: 10, child: Text('10')),
                  ],
                  onChanged: (v) => setS(() => minutes = v ?? 2),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: who == null ? null : () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );

    if (ok == true && who != null) {
      final b = _skaters.putIfAbsent(who!, () => _SkaterBox());
      b.pim += minutes;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Penalty logged: #$who  $minutes min')));
    }
  }

  // NEW: Faceoff logger (fixes "_logFaceoff not defined" error)
Future<void> _logFaceoff() async {
  if (widget.players.isEmpty) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Add players to your roster first.')),
    );
    return;
  }

  String? jersey;   // jersey number
  bool won = true;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('Log Faceoff'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Player',
                  border: OutlineInputBorder(),
                ),
                value: jersey,
                items: widget.players.map((p) => DropdownMenuItem(
                  value: p.number,
                  child: Text('#${p.number}  ${p.name}'),
                )).toList(),
                onChanged: (v) => setS(() => jersey = v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<bool>(
                value: won,
                decoration: const InputDecoration(
                  labelText: 'Result',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: true,  child: Text('Win')),
                  DropdownMenuItem(value: false, child: Text('Loss')),
                ],
                onChanged: (v) => setS(() => won = v ?? true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: jersey == null ? null : () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    ),
  );

  if (ok == true && jersey != null) {
    // update live roster tallies
    final p = widget.players.firstWhere((e) => e.number == jersey, orElse: () => widget.players.first);
    if (won) {
      p.faceoffWins += 1;
    } else {
      p.faceoffLosses += 1;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Faceoff ${won ? "WIN" : "LOSS"} logged for #$jersey')),
    );
    setState(() {});
  }
}

  Future<void> _commitGameToSeason() async {
    if (widget.season.currentSeasonName == null || widget.season.currentSeasonName!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create/select a Season on the Season tab first.')));
      return;
    }
    final opponent = _opponentCtrl.text.trim();
    final time = _gameTimeCtrl.text.trim();
    if (opponent.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter Opponent before committing.')));
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Commit this game to Season?'),
        content: Text(
          'Season: ${widget.season.currentSeasonName}\n'
          'Opponent: $opponent\n'
          'Time: ${time.isEmpty ? "(not set)" : time}\n'
          'Score: $_scoreUs - $_scoreOpp\n'
          'Shots Against (total): $_saTotal\n'
          'Goals Against (total): $_gaTotal\n\n'
          'This will snapshot current roster stats for this single game.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Commit')),
        ],
      ),
    );
    if (confirm != true) return;

    // Build per-game snapshot for each roster player
    // - Skaters: use _skaters box for G, A, SOG, PIM, Faceoffs, LL/LR/HL/HR; plusMinus comes from the Roster tab (local)
    // - Goalie: assign SA/GA to the first goalie on the roster (if any)
    String? goalieNum;
    for (final p in widget.players) {
      if (p.position == 'Goalie') {
        goalieNum = p.number;
        break;
      }
    }

    final rosterSnapshot = widget.players.map((p) {
      final box = _skaters[p.number]; // may be null if didn’t record activity
      final isGoalie = p.position == 'Goalie';
      final sf = isGoalie && p.number == goalieNum ? _saTotal : 0;
      final ga = isGoalie && p.number == goalieNum ? _gaTotal : 0;

      return PlayerGameStat(
        number: p.number,
        name: p.name,
        position: p.position,
        plusMinus: p.plusMinus,
        goals: box?.goals ?? 0,
        assists: box?.assists ?? 0,
        shotsOnGoal: box?.sog ?? 0,
        penaltyMinutes: box?.pim ?? 0,
        faceoffWins: box?.fow ?? 0,
        faceoffLosses: box?.fol ?? 0,
        lowLeft: box?.ll ?? 0,
        lowRight: box?.lr ?? 0,
        highLeft: box?.hl ?? 0,
        highRight: box?.hr ?? 0,
        shotsFaced: sf,
        goalsAgainst: ga,
      );
    }).toList();

    final game = SeasonGame(
      opponent: opponent,
      gameTime: time,
      dateIso: DateTime.now().toIso8601String(),
      shotsAgainst: _saTotal,
      goalsAgainst: _gaTotal,
      rosterStats: rosterSnapshot,
    );

    await widget.season.addGame(game);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Game committed to season.')));
    // Optionally reset per-game accumulators (leave scoreboard/shots if you like)
    _skaters.clear();
  }

  @override
  Widget build(BuildContext context) {
    const legend = Wrap(
      spacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _LegendSwatch(color: Colors.green, label: 'Goal (Us)'),
        _LegendSwatch(color: Colors.blue, label: 'Saved (Us)'),
        _LegendSwatch(color: Colors.orange, label: 'Missed (Us)'),
        _LegendSwatch(color: Colors.grey, label: 'Blocked (Us)'),
        _LegendSwatch(color: Colors.deepPurple, label: 'Goal (Opp)'),
        _LegendSwatch(color: Colors.indigo, label: 'Saved (Opp)'),
      ],
    );

    return Column(
      children: [
        // Game meta row (persisted)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _opponentCtrl,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Opponent',
                    hintText: 'e.g., 10U Blue',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: TextField(
                  controller: _gameTimeCtrl,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Game Time',
                    hintText: 'e.g., 10:30 AM',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              if (_opponentCtrl.text.isNotEmpty || _gameTimeCtrl.text.isNotEmpty)
                Chip(
                  label: Text(
                    '${_opponentCtrl.text.isEmpty ? "Opponent" : _opponentCtrl.text} • ${_gameTimeCtrl.text.isEmpty ? "Time" : _gameTimeCtrl.text}',
                  ),
                ),
              FilledButton.icon(
                onPressed: _commitGameToSeason,
                icon: const Icon(Icons.save_as),
                label: const Text('Commit This Game to Season'),
              ),
            ],
          ),
        ),

        // Scoreboard + controls
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Scoreboard
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFE0E0E0)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Our score -',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () async {
                        setState(() => _scoreUs = (_scoreUs > 0) ? _scoreUs - 1 : 0);
                        await _saveScoreboard();
                      },
                    ),
                    Text('Us', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(width: 6),
                    Text('$_scoreUs', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    const Text(':', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 10),
                    Text('$_scoreOpp', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 6),
                    Text('Opp', style: Theme.of(context).textTheme.labelLarge),
                    IconButton(
                      tooltip: 'Opponent score -',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () async {
                        setState(() => _scoreOpp = (_scoreOpp > 0) ? _scoreOpp - 1 : 0);
                        await _saveScoreboard();
                      },
                    ),
                    IconButton(
                      tooltip: 'Our score +',
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () async {
                        setState(() => _scoreUs += 1);
                        await _saveScoreboard();
                      },
                    ),
                    IconButton(
                      tooltip: 'Opponent score +',
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () async {
                        setState(() => _scoreOpp += 1);
                        await _saveScoreboard();
                      },
                    ),
                  ],
                ),
              ),

              // Period selector
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Text('Period:', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('1')),
                    ButtonSegment(value: 2, label: Text('2')),
                    ButtonSegment(value: 3, label: Text('3')),
                    ButtonSegment(value: 4, label: Text('OT')),
                  ],
                  selected: {_period},
                  onSelectionChanged: (s) => _setPeriod(s.first),
                ),
              ]),

              // Undo/Clear
              FilledButton.icon(onPressed: _undoLast, icon: const Icon(Icons.undo), label: const Text('Undo Last')),
              OutlinedButton.icon(
                onPressed: _clearPeriod,
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Clear Period'),
              ),

              // SA/GA counters
              Row(mainAxisSize: MainAxisSize.min, children: [
                _Counter(
                  label: 'SA P$_period',
                  value: _sa[_period] ?? 0,
                  onInc: () async {
                    setState(() => _sa[_period] = (_sa[_period] ?? 0) + 1);
                    await _saveCounters();
                  },
                  onDec: () async {
                    setState(() => _sa[_period] = (_sa[_period] ?? 0) > 0 ? (_sa[_period]! - 1) : 0);
                    await _saveCounters();
                  },
                ),
                const SizedBox(width: 10),
                _Counter(
                  label: 'GA P$_period',
                  value: _ga[_period] ?? 0,
                  onInc: () async {
                    setState(() => _ga[_period] = (_ga[_period] ?? 0) + 1);
                    await _saveCounters();
                  },
                  onDec: () async {
                    setState(() => _ga[_period] = (_ga[_period] ?? 0) > 0 ? (_ga[_period]! - 1) : 0);
                    await _saveCounters();
                  },
                ),
                const SizedBox(width: 12),
                Chip(label: Text('SA Total: $_saTotal')),
                Chip(label: Text('GA Total: $_gaTotal')),
              ]),

              // Penalty + Faceoff buttons
              OutlinedButton.icon(
                onPressed: _logPenalty,
                icon: const Icon(Icons.timer_off_outlined),
                label: const Text('Log Penalty'),
              ),
              OutlinedButton.icon(
                onPressed: _logFaceoff,
                icon: const Icon(Icons.sports_hockey_outlined),
                label: const Text('Log Faceoff'),
              ),

              legend,
            ],
          ),
        ),
        const Divider(height: 1),

        // Rink area – fixed aspect ratio, max width
        Expanded(
          child: Center(
            child: LayoutBuilder(
              builder: (context, c) {
                final maxWidth = math.min(c.maxWidth, 900.0);
                return SizedBox(
                  width: maxWidth,
                  child: AspectRatio(
                    aspectRatio: 200 / 85,
                    child: GestureDetector(
                      onTapDown: (d) => _onTapRink(d.localPosition, Size(maxWidth, maxWidth * 85 / 200)),
                      child: CustomPaint(painter: FullRinkPainter(_currentShots)),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

// small internal structs
class _SkaterBox {
  int goals = 0;
  int assists = 0;
  int sog = 0;
  int pim = 0;
  int ll = 0;
  int lr = 0;
  int hl = 0;
  int hr = 0;
  int fow = 0; // faceoff wins
  int fol = 0; // faceoff losses
}

enum ShotLocation { lowLeft, lowRight, highLeft, highRight }

class _ShotMeta {
  _ShotMeta({
    required this.shooterNumber,
    required this.shooterName,
    required this.location,
    this.a1Number,
    this.a1Name,
    this.a2Number,
    this.a2Name,
  });
  final String shooterNumber;
  final String shooterName;
  final ShotLocation location;
  final String? a1Number;
  final String? a1Name;
  final String? a2Number;
  final String? a2Name;
}
class ShotPoint {
  ShotPoint({
    required this.x,
    required this.y,
    required this.result,
    required this.forUs,
  });

  final double x;
  final double y;
  final String result;
  final bool forUs;

  Map<String, dynamic> toJson() => {
    'x': x,
    'y': y,
    'result': result,
    'forUs': forUs,
  };

  static ShotPoint fromJson(Map<String, dynamic> j) => ShotPoint(
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    result: j['result'] as String? ?? 'Saved',
    forUs: j['forUs'] as bool? ?? true,
  );
}
/* =======================
   ROSTER TAB (Our Team)
   ======================= */

const kPositions = <String>['Forward', 'Defense', 'Goalie'];

class RosterTab extends StatefulWidget {
  const RosterTab({super.key, required this.players, required this.onRosterChanged});
  final List<Player> players;
  final Future<void> Function() onRosterChanged;

  @override
  State<RosterTab> createState() => _RosterTabState();
}

class _RosterTabState extends State<RosterTab> {
  final _nameCtrl = TextEditingController();
  final _numCtrl = TextEditingController();
  String _position = kPositions.first;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _numCtrl.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    await widget.onRosterChanged();
  }

  void _add() async {
    final name = _nameCtrl.text.trim();
    final num = _numCtrl.text.trim();
    if (name.isEmpty || num.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter Name and Number')));
      return;
    }
    setState(() {
      widget.players.add(Player(name: name, number: num, position: _position));
      widget.players.sort((a, b) => (int.tryParse(a.number) ?? 0).compareTo(int.tryParse(b.number) ?? 0));
      _nameCtrl.clear();
      _numCtrl.clear();
      _position = kPositions.first;
    });
    await _persist();
  }

  Future<void> _saveTemplate() async {
    final name = await _askForName(context, title: 'Save Team Roster As');
    if (name == null || name.trim().isEmpty) return;
    final ok = await RosterStorage.saveTemplate(
      libraryKey: RosterStorage.teamKey,
      templateName: name.trim(),
      players: widget.players,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Saved "$name"' : 'Failed to save "$name"')));
  }

  Future<void> _loadTemplate() async {
    final picked = await _pickTemplate(context, libraryKey: RosterStorage.teamKey, title: 'Load Team Roster');
    if (picked == null) return;
    setState(() {
      widget.players
        ..clear()
        ..addAll(picked);
      widget.players.sort((a, b) => (int.tryParse(a.number) ?? 0).compareTo(int.tryParse(b.number) ?? 0));
    });
    await _persist();
  }

  Future<void> _deleteTemplate() async {
    final name = await _chooseTemplateName(context, libraryKey: RosterStorage.teamKey, title: 'Delete Team Roster Template');
    if (name == null) return;
    final ok = await RosterStorage.deleteTemplate(libraryKey: RosterStorage.teamKey, templateName: name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Deleted "$name"' : 'Failed to delete "$name"')));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Team Roster (+/- local)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              OverflowBar(spacing: 8, children: [
                OutlinedButton.icon(onPressed: _saveTemplate, icon: const Icon(Icons.save_outlined), label: const Text('Save as Template')),
                OutlinedButton.icon(onPressed: _loadTemplate, icon: const Icon(Icons.folder_open), label: const Text('Load Template')),
                IconButton(onPressed: _deleteTemplate, tooltip: 'Delete Template', icon: const Icon(Icons.delete_outline)),
              ]),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(isDense: true, labelText: 'Player Name', border: OutlineInputBorder()),
                ),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _numCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(isDense: true, labelText: 'Number', border: OutlineInputBorder()),
                ),
              ),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<String>(
                  value: _position,
                  items: kPositions.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                  onChanged: (v) => setState(() => _position = v ?? kPositions.first),
                  decoration: const InputDecoration(isDense: true, labelText: 'Position', border: OutlineInputBorder()),
                ),
              ),
              FilledButton.icon(onPressed: _add, icon: const Icon(Icons.person_add_alt_1), label: const Text('Add Player')),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: widget.players.isEmpty
                ? const Center(child: Text('No players yet — add a few above or load a template.'))
                : ListView.separated(
                    itemCount: widget.players.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final p = widget.players[i];
                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFFE0E0E0)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                          child: Row(
                            children: [
                              CircleAvatar(child: Text(p.number.isEmpty ? '?' : p.number)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(p.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                    Text('No. ${p.number} • ${p.position}', style: const TextStyle(color: Colors.black54)),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '-1',
                                onPressed: () async {
                                  setState(() => p.plusMinus--);
                                  await _persist();
                                },
                                icon: const Icon(Icons.exposure_neg_1),
                              ),
                              Text('${p.plusMinus}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                              IconButton(
                                tooltip: '+1',
                                onPressed: () async {
                                  setState(() => p.plusMinus++);
                                  await _persist();
                                },
                                icon: const Icon(Icons.exposure_plus_1),
                              ),
                              IconButton(
                                tooltip: 'Remove',
                                onPressed: () async {
                                  setState(() => widget.players.removeAt(i));
                                  await _persist();
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/* =======================
   OPPONENTS TAB
   ======================= */

class OpponentsTab extends StatefulWidget {
  const OpponentsTab({
    super.key,
    required this.opponents,
    required this.onTeamNameChanged,
    required this.onRosterChanged,
  });
  final List<Player> opponents;
  final ValueChanged<String> onTeamNameChanged;
  final Future<void> Function() onRosterChanged;

  @override
  State<OpponentsTab> createState() => _OpponentsTabState();
}

class _OpponentsTabState extends State<OpponentsTab> {
  final _teamCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _numCtrl = TextEditingController();
  String _position = kPositions.first;

  @override
  void dispose() {
    _teamCtrl.dispose();
    _nameCtrl.dispose();
    _numCtrl.dispose();
    super.dispose();
  }

  Future<void> _persist() async {
    await widget.onRosterChanged();
  }

  void _addOpp() async {
    final name = _nameCtrl.text.trim();
    final num = _numCtrl.text.trim();
    if (name.isEmpty || num.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter Name and Number')));
      return;
    }
    setState(() {
      widget.opponents.add(Player(name: name, number: num, position: _position));
      widget.opponents.sort((a, b) => (int.tryParse(a.number) ?? 0).compareTo(int.tryParse(b.number) ?? 0));
      _nameCtrl.clear();
      _numCtrl.clear();
      _position = kPositions.first;
    });
    await _persist();
  }

  Future<void> _saveTemplate() async {
    final name = await _askForName(context, title: 'Save Opponent Roster As');
    if (name == null || name.trim().isEmpty) return;
    final ok = await RosterStorage.saveTemplate(
      libraryKey: RosterStorage.opponentKey,
      templateName: name.trim(),
      players: widget.opponents,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Saved "$name"' : 'Failed to save "$name"')));
  }

  Future<void> _loadTemplate() async {
    final picked = await _pickTemplate(context, libraryKey: RosterStorage.opponentKey, title: 'Load Opponent Roster');
    if (picked == null) return;
    setState(() {
      widget.opponents
        ..clear()
        ..addAll(picked);
      widget.opponents.sort((a, b) => (int.tryParse(a.number) ?? 0).compareTo(int.tryParse(b.number) ?? 0));
    });
    await _persist();
  }

  Future<void> _deleteTemplate() async {
    final name = await _chooseTemplateName(context, libraryKey: RosterStorage.opponentKey, title: 'Delete Opponent Template');
    if (name == null) return;
    final ok = await RosterStorage.deleteTemplate(libraryKey: RosterStorage.opponentKey, templateName: name);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Deleted "$name"' : 'Failed to delete "$name"')));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Opponent Roster', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              OverflowBar(spacing: 8, children: [
                OutlinedButton.icon(onPressed: _saveTemplate, icon: const Icon(Icons.save_outlined), label: const Text('Save as Template')),
                OutlinedButton.icon(onPressed: _loadTemplate, icon: const Icon(Icons.folder_open), label: const Text('Load Template')),
                IconButton(onPressed: _deleteTemplate, tooltip: 'Delete Template', icon: const Icon(Icons.delete_outline)),
              ]),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 340,
            child: TextField(
              controller: _teamCtrl,
              onChanged: widget.onTeamNameChanged,
              decoration: const InputDecoration(isDense: true, labelText: 'Opponent Team Name', border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(isDense: true, labelText: 'Player Name', border: OutlineInputBorder()),
                ),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _numCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(isDense: true, labelText: 'Number', border: OutlineInputBorder()),
                ),
              ),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<String>(
                  value: _position,
                  items: kPositions.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                  onChanged: (v) => setState(() => _position = v ?? kPositions.first),
                  decoration: const InputDecoration(isDense: true, labelText: 'Position', border: OutlineInputBorder()),
                ),
              ),
              FilledButton.icon(onPressed: _addOpp, icon: const Icon(Icons.person_add_alt_1), label: const Text('Add Opponent')),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: widget.opponents.isEmpty
                ? const Center(child: Text('No opponents yet — add a few above or load a template.'))
                : ListView.separated(
                    itemCount: widget.opponents.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final p = widget.opponents[i];
                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFFE0E0E0)),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(child: Text(p.number.isEmpty ? '?' : p.number)),
                          title: Text(p.name),
                          subtitle: Text('No. ${p.number} • ${p.position}'),
                          trailing: IconButton(
                            tooltip: 'Remove',
                            onPressed: () async {
                              setState(() => widget.opponents.removeAt(i));
                              await _persist();
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/* =======================
   SEASON TAB — Manage season + summaries + leaderboards + search + CSV export
   ======================= */

class SeasonTab extends StatefulWidget {
  const SeasonTab({super.key, required this.season, required this.getCurrentTeam});
  final SeasonState season;
  final List<Player> Function() getCurrentTeam;

  @override
  State<SeasonTab> createState() => _SeasonTabState();
}

class _SeasonTabState extends State<SeasonTab> {
  String? _selectedSeason;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selectedSeason = widget.season.currentSeasonName;
  }

  Future<void> _createSeason() async {
    final name = await _askForName(context, title: 'Create New Season');
    if (name == null || name.trim().isEmpty) return;
    await widget.season.setCurrentSeason(name.trim());
    setState(() {
      _selectedSeason = widget.season.currentSeasonName;
      _query = '';
    });
  }

  Future<void> _pickSeason() async {
    final names = await widget.season.listSeasons();
    if (names.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No seasons found — create one.')));
      return;
    }
    String? chosen = names.first;
    final picked = await showDialog<String?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Select Season'),
          content: DropdownButton<String>(
            value: chosen,
            isExpanded: true,
            items: names.map((n) => DropdownMenuItem(value: n, child: Text(n))).toList(),
            onChanged: (v) => setS(() => chosen = v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, chosen), child: const Text('Select')),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await widget.season.setCurrentSeason(picked);
    setState(() {
      _selectedSeason = widget.season.currentSeasonName;
      _query = '';
    });
  }

  Future<void> _resetSeason() async {
    if (widget.season.currentSeasonName == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No active season.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Season?'),
        content: Text('This will delete all games for "${widget.season.currentSeasonName}".'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton.tonal(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) {
      await widget.season.clearCurrentSeason();
      setState(() {});
    }
  }

  Future<void> _exportCsv() async {
    if (widget.season.currentSeasonName == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Select a season first.')));
      return;
    }
    try {
      final csv = widget.season.buildSeasonCsv();
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/hockey_stats_${widget.season.currentSeasonName!.replaceAll(" ", "_")}.csv');
      await file.writeAsString(csv);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Exported CSV to: ${file.path}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV export failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final games = widget.season.games;
    final allTotals = widget.season.buildPlayerTotals();

    // Search/filter
    final q = _query.trim().toLowerCase();
    final totals = q.isEmpty
        ? allTotals
        : allTotals.where((t) {
            final s = '${t.number} ${t.name} ${t.position}'.toLowerCase();
            return s.contains(q);
          }).toList();

    // Simple leaderboards
    List<PlayerSeasonTotals> sortCopy(List<PlayerSeasonTotals> src, int Function(PlayerSeasonTotals, PlayerSeasonTotals) cmp) {
      final c = [...src];
      c.sort(cmp);
      return c;
    }

    final topGoals   = sortCopy(allTotals, (a,b) => (b.goals).compareTo(a.goals)).take(5).toList();
    final topPoints  = sortCopy(allTotals, (a,b) => (b.points).compareTo(a.points)).take(5).toList();
    final topShots   = sortCopy(allTotals, (a,b) => (b.shotsOnGoal).compareTo(a.shotsOnGoal)).take(5).toList();
    final topPIM     = sortCopy(allTotals, (a,b) => (b.penaltyMinutes).compareTo(a.penaltyMinutes)).take(5).toList();
    final topFO      = sortCopy(allTotals, (a,b) => (b.faceoffPct).compareTo(a.faceoffPct)).take(5).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Chip(
                label: Text(_selectedSeason == null ? 'No Season Selected' : 'Season: $_selectedSeason'),
              ),
              FilledButton.icon(
                onPressed: _createSeason,
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('New Season'),
              ),
              OutlinedButton.icon(
                onPressed: _pickSeason,
                icon: const Icon(Icons.folder_open),
                label: const Text('Select Season'),
              ),
              IconButton(
                tooltip: 'Reset current season',
                onPressed: _resetSeason,
                icon: const Icon(Icons.delete_forever_outlined),
              ),
              const SizedBox(width: 8),
              // Search box
              SizedBox(
                width: 240,
                child: TextField(
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Search players',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => _query = ''),
                icon: const Icon(Icons.clear),
                label: const Text('Clear'),
              ),
              const SizedBox(width: 8),
              // Export CSV (includes hidden heatmap columns)
              FilledButton.icon(
                onPressed: _exportCsv,
                icon: const Icon(Icons.file_download),
                label: const Text('Export CSV'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Game summaries
          Text('Games (${games.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Expanded(
            child: games.isEmpty
                ? const Center(child: Text('No games committed yet. Use "Commit This Game to Season" on the Rink tab.'))
                : ListView.separated(
                    itemCount: games.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final g = games[i];
                      return Card(
                        elevation: 0,
                        child: ListTile(
                          title: Text('${g.opponent} • ${_prettyTime(g.gameTime)}'),
                          subtitle: Text('SA: ${g.shotsAgainst} • GA: ${g.goalsAgainst}  •  ${_prettyDate(g.dateIso)}'),
                          trailing: IconButton(
                            tooltip: 'Delete game',
                            onPressed: () async {
                              await widget.season.deleteGameAt(i);
                              setState(() {});
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                          onTap: () {
                            // Per-game roster detail
                            showDialog(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Roster Stats — ${g.opponent}'),
                                content: SizedBox(
                                  width: 460,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const SizedBox(height: 8),
                                      ...g.rosterStats.map((r) => ListTile(
                                            dense: true,
                                            title: Text('${r.name}  (#${r.number}) • ${r.position}'),
                                            subtitle: Text(
                                              'G ${r.goals}  A ${r.assists}  SOG ${r.shotsOnGoal}  PIM ${r.penaltyMinutes}  '
                                              'FO ${r.faceoffWins}-${r.faceoffLosses}',
                                            ),
                                            trailing: Text(
                                              r.plusMinus >= 0 ? '+${r.plusMinus}' : '${r.plusMinus}',
                                              style: const TextStyle(fontWeight: FontWeight.w700),
                                            ),
                                          )),
                                    ],
                                  ),
                                ),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                                ],
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),

          const SizedBox(height: 10),

          // Leaderboards
          Text('Leaderboards', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _board('Goals', topGoals, (t) => '${t.goals}'),
                const SizedBox(width: 8),
                _board('Points', topPoints, (t) => '${t.points}'),
                const SizedBox(width: 8),
                _board('Shots on Goal', topShots, (t) => '${t.shotsOnGoal}'),
                const SizedBox(width: 8),
                _board('Penalty Minutes', topPIM, (t) => '${t.penaltyMinutes}'),
                const SizedBox(width: 8),
                _board('Faceoff %', topFO, (t) => '${(t.faceoffPct * 100).toStringAsFixed(1)}%'),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Player totals
          Text('Player Totals', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Expanded(
            child: totals.isEmpty
                ? const Center(child: Text('Totals will appear after you commit games.'))
                : ListView.separated(
                    itemCount: totals.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final t = totals[i];
                      final draws = t.faceoffWins + t.faceoffLosses;
                      final fo = draws == 0 ? '-' : '${t.faceoffWins}-${t.faceoffLosses}  (${(t.faceoffPct * 100).toStringAsFixed(0)}%)';
                      return ListTile(
                        leading: CircleAvatar(child: Text(t.number)),
                        title: Text(t.name),
                        subtitle: Text(
                          '${t.position}  •  GP ${t.gamesPlayed}   +/- ${t.plusMinus}   '
                          'G ${t.goals}  A ${t.assists}  PTS ${t.points}  '
                          'SOG ${t.shotsOnGoal}  PIM ${t.penaltyMinutes}  FO $fo',
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _prettyDate(String iso) {
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.month}/${d.day}/${d.year}';
    } catch (_) {
      return iso;
    }
  }

  String _prettyTime(String t) => t.isEmpty ? 'Time N/A' : t;

  Widget _board(String title, List<PlayerSeasonTotals> list, String Function(PlayerSeasonTotals) val) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E0E0)),
      ),
      child: SizedBox(
        width: 260,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ...list.map((t) => Row(
                    children: [
                      SizedBox(width: 32, child: Text(t.number, textAlign: TextAlign.right)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(t.name, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 8),
                      Text(val(t), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  )),
            ],
          ),
        ),
      ),
    );
  }
}

/* =======================
   UI HELPERS
   ======================= */

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 16, height: 16, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Text(label),
    ]);
  }
}

class _Counter extends StatelessWidget {
  const _Counter({required this.label, required this.value, required this.onInc, required this.onDec});
  final String label;
  final int value;
  final VoidCallback onInc;
  final VoidCallback onDec;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE0E0E0)), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: onDec, tooltip: 'Dec'),
        Text('$label: $value', style: const TextStyle(fontWeight: FontWeight.w600)),
        IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: onInc, tooltip: 'Inc'),
      ]),
    );
  }
}
/* =======================
   SEASON STATE (storage + helpers)
   ======================= */

class SeasonState {
  static const _kCurrentSeasonName = 'season_current_name';
  static const _kSeasonsSet = 'season_names'; // stores list of season names
  static String _gamesKey(String seasonName) => 'season_${seasonName}_games';

  String? currentSeasonName;
  final List<SeasonGame> games = [];

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    currentSeasonName = sp.getString(_kCurrentSeasonName);
    await _loadGames();
  }

  Future<void> _loadGames() async {
    games.clear();
    if (currentSeasonName == null) return;
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_gamesKey(currentSeasonName!));
    if (raw == null || raw.isEmpty) return;
    final List list = jsonDecode(raw) as List;
    games.addAll(list.map((e) => SeasonGame.fromJson(e as Map<String, dynamic>)));
  }

  Future<void> _saveGames() async {
    if (currentSeasonName == null) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _gamesKey(currentSeasonName!),
      jsonEncode(games.map((g) => g.toJson()).toList()),
    );
  }

  Future<List<String>> listSeasons() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getStringList(_kSeasonsSet) ?? <String>[];
    raw.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return raw;
  }

  Future<void> setCurrentSeason(String name) async {
    final sp = await SharedPreferences.getInstance();
    // ensure season name exists in list
    final names = sp.getStringList(_kSeasonsSet) ?? <String>[];
    if (!names.contains(name)) {
      names.add(name);
      await sp.setStringList(_kSeasonsSet, names);
    }
    currentSeasonName = name;
    await sp.setString(_kCurrentSeasonName, name);
    await _loadGames();
  }

  Future<void> clearCurrentSeason() async {
    if (currentSeasonName == null) return;
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_gamesKey(currentSeasonName!));
    games.clear();
    await _saveGames(); // saves empty list
  }

  Future<void> addGame(SeasonGame game) async {
    games.add(game);
    await _saveGames();
  }

  Future<void> deleteGameAt(int index) async {
    if (index < 0 || index >= games.length) return;
    games.removeAt(index);
    await _saveGames();
  }

  /// Build CSV export string for the current season
  String buildSeasonCsv() {
    final totals = buildPlayerTotals();
    final buffer = StringBuffer();

    // CSV Header
    buffer.writeln('Number,Name,Position,GP,+/-,G,A,PTS,SOG,PIM,FO_W,FO_L,FO_%,LL,LR,HL,HR,SF,GA,Saves,Save%,GAA');

    // CSV Data rows
    for (final t in totals) {
      final draws = t.faceoffWins + t.faceoffLosses;
      final fop = draws == 0 ? 0 : (t.faceoffWins / draws);
      buffer.writeln('${t.number},${t.name},${t.position},${t.gamesPlayed},${t.plusMinus},'
          '${t.goals},${t.assists},${t.points},${t.shotsOnGoal},${t.penaltyMinutes},'
          '${t.faceoffWins},${t.faceoffLosses},${fop.toStringAsFixed(3)},'
          '${t.lowLeft},${t.lowRight},${t.highLeft},${t.highRight},'
          '${t.shotsFaced},${t.goalsAgainst},${t.saves},${t.savePct.toStringAsFixed(3)},${t.gaa.toStringAsFixed(2)}');
    }

    return buffer.toString();
  }

  /// Build season totals per player from committed games.
  List<PlayerSeasonTotals> buildPlayerTotals() {
    final Map<String, _Agg> agg = {}; // key: jersey|name

    for (final g in games) {
      for (final r in g.rosterStats) {
        final key = '${r.number}|${r.name}';
        final a = agg.putIfAbsent(key, () => _Agg(number: r.number, name: r.name, pos: r.position));
        a.gp += 1;
        a.pm += r.plusMinus;

        // Skater
        a.g += r.goals;
        a.as1 += r.assists;
        a.sog += r.shotsOnGoal;
        a.pim += r.penaltyMinutes;
        a.fow += r.faceoffWins;
        a.fol += r.faceoffLosses;
        a.ll += r.lowLeft;
        a.lr += r.lowRight;
        a.hl += r.highLeft;
        a.hr += r.highRight;

        // Goalie
        a.sf += r.shotsFaced;
        a.ga += r.goalsAgainst;
      }
    }

    final list = agg.values
        .map<PlayerSeasonTotals>((a) => PlayerSeasonTotals(
              number: a.number,
              name: a.name,
              position: a.pos,
              gamesPlayed: a.gp,
              plusMinus: a.pm,
              goals: a.g,
              assists: a.as1,
              shotsOnGoal: a.sog,
              penaltyMinutes: a.pim,
              faceoffWins: a.fow,
              faceoffLosses: a.fol,
              lowLeft: a.ll,
              lowRight: a.lr,
              highLeft: a.hl,
              highRight: a.hr,
              shotsFaced: a.sf,
              goalsAgainst: a.ga,
            ))
        .toList();

    // Sort by jersey number
    list.sort((a, b) => (int.tryParse(a.number) ?? 0).compareTo(int.tryParse(b.number) ?? 0));
    return list;
  }
}

/* Helper aggregator used only inside buildPlayerTotals */
class _Agg {
  _Agg({required this.number, required this.name, required this.pos});
  final String number;
  final String name;
  final String pos;

  int gp = 0;
  int pm = 0;

  // Skater
  int g = 0;
  int as1 = 0;
  int sog = 0;
  int pim = 0;
  int ll = 0;
  int lr = 0;
  int hl = 0;
  int hr = 0;
  int fow = 0;
  int fol = 0;

  // Goalie
  int sf = 0;
  int ga = 0;
}

/* =======================
   MODELS (single source of truth)
   ======================= */

class Player {
  Player({
    required this.name,
    required this.number,
    required this.position,   // 'Forward' | 'Defense' | 'Goalie'
    this.plusMinus = 0,
    this.faceoffWins = 0,     // <-- added
    this.faceoffLosses = 0,   // <-- added
  });

  final String name;
  final String number;
  final String position;
  int plusMinus;

  // Faceoff tallies (needed by UI + JSON)
  int faceoffWins;
  int faceoffLosses;

  Map<String, dynamic> toJson() => {
        'name': name,
        'number': number,
        'pos': position,
        'pm': plusMinus,
        'fw': faceoffWins,     // <-- added
        'fl': faceoffLosses,   // <-- added
      };

  static Player fromJson(Map<String, dynamic> j) => Player(
        name: j['name'] ?? '',
        number: j['number'] ?? '',
        position: j['pos'] ?? 'Forward',
        plusMinus: (j['pm'] ?? 0) as int,
        faceoffWins: (j['fw'] ?? 0) as int,    // <-- added
        faceoffLosses: (j['fl'] ?? 0) as int,  // <-- added
      );
}

// Snapshot of a player's stats for a single game
class PlayerGameStat {
  PlayerGameStat({
    required this.number,
    required this.name,
    required this.position,     // Forward / Defense / Goalie
    required this.plusMinus,

    // Skater per-game
    this.goals = 0,
    this.assists = 0,
    this.shotsOnGoal = 0,       // SOG only (misses not counted)
    this.penaltyMinutes = 0,
    this.faceoffWins = 0,
    this.faceoffLosses = 0,

    // Shot placement (for heatmaps; kept out of UI)
    this.lowLeft = 0,
    this.lowRight = 0,
    this.highLeft = 0,
    this.highRight = 0,

    // Goalie per-game
    this.shotsFaced = 0,
    this.goalsAgainst = 0,
  });

  final String number;
  final String name;
  final String position;
  final int plusMinus;

  // Skater per-game
  final int goals;
  final int assists;
  final int shotsOnGoal;
  final int penaltyMinutes;
  final int faceoffWins;
  final int faceoffLosses;

  // Shot placement counters (heatmap use only)
  final int lowLeft;
  final int lowRight;
  final int highLeft;
  final int highRight;

  // Goalie per-game
  final int shotsFaced;
  final int goalsAgainst;

  // Convenience
  int get points => goals + assists;
  int get saves => (shotsFaced - goalsAgainst).clamp(0, shotsFaced);
  double get savePct => shotsFaced == 0 ? 0 : saves / shotsFaced;
  double get gaa => goalsAgainst.toDouble();

  Map<String, dynamic> toJson() => {
        'num': number,
        'name': name,
        'pos': position,
        'pm': plusMinus,
        'g': goals,
        'a': assists,
        'sog': shotsOnGoal,
        'pim': penaltyMinutes,
        'fw': faceoffWins,
        'fl': faceoffLosses,
        'll': lowLeft,
        'lr': lowRight,
        'hl': highLeft,
        'hr': highRight,
        'sf': shotsFaced,
        'ga': goalsAgainst,
      };

  static PlayerGameStat fromJson(Map<String, dynamic> j) => PlayerGameStat(
        number: j['num'] ?? '',
        name: j['name'] ?? '',
        position: j['pos'] ?? 'Forward',
        plusMinus: (j['pm'] ?? 0) as int,
        goals: (j['g'] ?? 0) as int,
        assists: (j['a'] ?? 0) as int,
        shotsOnGoal: (j['sog'] ?? 0) as int,
        penaltyMinutes: (j['pim'] ?? 0) as int,
        faceoffWins: (j['fw'] ?? 0) as int,
        faceoffLosses: (j['fl'] ?? 0) as int,
        lowLeft: (j['ll'] ?? 0) as int,
        lowRight: (j['lr'] ?? 0) as int,
        highLeft: (j['hl'] ?? 0) as int,
        highRight: (j['hr'] ?? 0) as int,
        shotsFaced: (j['sf'] ?? 0) as int,
        goalsAgainst: (j['ga'] ?? 0) as int,
      );
}

// What we store per committed game
class SeasonGame {
  SeasonGame({
    required this.opponent,
    required this.gameTime,
    required this.dateIso,
    required this.shotsAgainst,
    required this.goalsAgainst,
    required this.rosterStats,
  });

  final String opponent;
  final String gameTime; // free text from UI
  final String dateIso;  // commit timestamp
  final int shotsAgainst;
  final int goalsAgainst;
  final List<PlayerGameStat> rosterStats;

  Map<String, dynamic> toJson() => {
        'opponent': opponent,
        'gameTime': gameTime,
        'dateIso': dateIso,
        'sa': shotsAgainst,
        'ga': goalsAgainst,
        'roster': rosterStats.map((e) => e.toJson()).toList(),
      };

  static SeasonGame fromJson(Map<String, dynamic> j) => SeasonGame(
        opponent: j['opponent'] ?? '',
        gameTime: j['gameTime'] ?? '',
        dateIso: j['dateIso'] ?? '',
        shotsAgainst: (j['sa'] ?? 0) as int,
        goalsAgainst: (j['ga'] ?? 0) as int,
        rosterStats: ((j['roster'] ?? []) as List)
            .map((e) => PlayerGameStat.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

// Derived season totals used in UI + CSV
class PlayerSeasonTotals {
  PlayerSeasonTotals({
    required this.number,
    required this.name,
    required this.position,
    required this.gamesPlayed,
    required this.plusMinus,
    required this.goals,
    required this.assists,
    required this.shotsOnGoal,
    required this.penaltyMinutes,
    required this.faceoffWins,
    required this.faceoffLosses,
    required this.lowLeft,
    required this.lowRight,
    required this.highLeft,
    required this.highRight,
    required this.shotsFaced,
    required this.goalsAgainst,
  });

  final String number;
  final String name;
  final String position;
  final int gamesPlayed;
  final int plusMinus;

  // Skater totals
  final int goals;
  final int assists;
  int get points => goals + assists;
  final int shotsOnGoal;
  final int penaltyMinutes;
  final int faceoffWins;
  final int faceoffLosses;
  double get faceoffPct {
    final draws = faceoffWins + faceoffLosses;
    return draws == 0 ? 0 : faceoffWins / draws;
  }

  // Heatmap counters (kept out of UI display but exported)
  final int lowLeft;
  final int lowRight;
  final int highLeft;
  final int highRight;

  // Goalie totals
  final int shotsFaced;
  final int goalsAgainst;
  int get saves => (shotsFaced - goalsAgainst).clamp(0, shotsFaced);
  double get savePct => shotsFaced == 0 ? 0 : saves / shotsFaced;
  double get gaa => gamesPlayed == 0 ? 0 : goalsAgainst / gamesPlayed;
}

/* =======================
   ROSTER STORAGE (shared_preferences)
   ======================= */

class RosterStorage {
  static const teamKey = 'roster_templates_team';
  static const opponentKey = 'roster_templates_opponent';

  static const currentTeamKey = 'current_team_roster';
  static const currentOppKey = 'current_opponent_roster';

  /// Map<String, List<Player>> saved under the given libraryKey.
  static Future<Map<String, List<Player>>> _getLibrary(String libraryKey) async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(libraryKey);
    if (raw == null || raw.isEmpty) return {};
    final Map<String, dynamic> decoded = jsonDecode(raw);
    return decoded.map((k, v) {
      final list = (v as List).map((e) => Player.fromJson(e as Map<String, dynamic>)).toList();
      return MapEntry(k, list);
    });
  }

  static Future<bool> _putLibrary(String libraryKey, Map<String, List<Player>> lib) async {
    final sp = await SharedPreferences.getInstance();
    final enc = lib.map((k, v) => MapEntry(k, v.map((p) => p.toJson()).toList()));
    return sp.setString(libraryKey, jsonEncode(enc));
  }

  // Templates
  static Future<bool> saveTemplate({
    required String libraryKey,
    required String templateName,
    required List<Player> players,
  }) async {
    final lib = await _getLibrary(libraryKey);
    lib[templateName] = players
        .map((p) => Player(
              name: p.name,
              number: p.number,
              position: p.position,
              plusMinus: 0,
              faceoffWins: 0,
              faceoffLosses: 0,
            ))
        .toList();
    return _putLibrary(libraryKey, lib);
  }

  static Future<List<String>> listTemplateNames(String libraryKey) async {
    final lib = await _getLibrary(libraryKey);
    final names = lib.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  static Future<List<Player>?> loadTemplate({
    required String libraryKey,
    required String templateName,
  }) async {
    final lib = await _getLibrary(libraryKey);
    return lib[templateName];
  }

  static Future<bool> deleteTemplate({
    required String libraryKey,
    required String templateName,
  }) async {
    final lib = await _getLibrary(libraryKey);
    if (!lib.containsKey(templateName)) return false;
    lib.remove(templateName);
    return _putLibrary(libraryKey, lib);
  }

  // Current rosters
  static Future<bool> saveCurrentTeam(List<Player> players) async {
    final sp = await SharedPreferences.getInstance();
    final enc = jsonEncode(players.map((p) => p.toJson()).toList());
    return sp.setString(currentTeamKey, enc);
  }

  static Future<List<Player>?> loadCurrentTeam() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(currentTeamKey);
    if (raw == null || raw.isEmpty) return null;
    final list = (jsonDecode(raw) as List).map((e) => Player.fromJson(e as Map<String, dynamic>)).toList();
    return list;
  }

  static Future<bool> saveCurrentOpponents(List<Player> players) async {
    final sp = await SharedPreferences.getInstance();
    final enc = jsonEncode(players.map((p) => p.toJson()).toList());
    return sp.setString(currentOppKey, enc);
  }

  static Future<List<Player>?> loadCurrentOpponents() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(currentOppKey);
    if (raw == null || raw.isEmpty) return null;
    final list = (jsonDecode(raw) as List).map((e) => Player.fromJson(e as Map<String, dynamic>)).toList();
    return list;
  }
}

/* =======================
   Small dialogs/util helpers
   ======================= */

Future<String?> _askForName(BuildContext context, {required String title}) async {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g., 2025 10U White'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

Future<List<Player>?> _pickTemplate(BuildContext context, {required String libraryKey, required String title}) async {
  final names = await RosterStorage.listTemplateNames(libraryKey);
  if (names.isEmpty) {
    return null;
  }
  String? chosen = names.first;
  if (!context.mounted) return null;
  final picked = await showDialog<String?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: DropdownButton<String>(
          value: chosen,
          isExpanded: true,
          items: names.map((n) => DropdownMenuItem(value: n, child: Text(n))).toList(),
          onChanged: (v) => setS(() => chosen = v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, chosen), child: const Text('Load')),
        ],
      ),
    ),
  );
  if (picked == null) return null;
  return RosterStorage.loadTemplate(libraryKey: libraryKey, templateName: picked);
}

Future<String?> _chooseTemplateName(BuildContext context, {required String libraryKey, required String title}) async {
  final names = await RosterStorage.listTemplateNames(libraryKey);
  if (names.isEmpty) {
    return null;
  }
  String? chosen = names.first;
  if (!context.mounted) return null;
  return showDialog<String?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: DropdownButton<String>(
          value: chosen,
          isExpanded: true,
          items: names.map((n) => DropdownMenuItem(value: n, child: Text(n))).toList(),
          onChanged: (v) => setS(() => chosen = v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton.tonal(onPressed: () => Navigator.pop(ctx, chosen), child: const Text('Delete')),
        ],
      ),
    ),
  );
}

/* =======================
   RINK PAINTER
   ======================= */

class FullRinkPainter extends CustomPainter {
  FullRinkPainter(this.shots);
  final List<ShotPoint> shots;

  static const double _nzDotOffsetFromBlueFracW = 0.028;
  static const double _nzDotDyFracH = 0.20;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;

    Paint stroke(Color c, double sw) => Paint()
      ..color = c
      ..strokeWidth = sw
      ..style = PaintingStyle.stroke;
    Paint fill(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.fill;

    // Boundary — black
    final outline = stroke(Colors.black, 4);
    final rinkPath = Path()
      ..addRRect(RRect.fromLTRBR(2, 2, w - 2, h - 2, Radius.circular(h * 0.12)));
    canvas.drawPath(rinkPath, outline);

    const red = Colors.red;
    const blue = Colors.blue;

    // Goal lines (7% inset from each end)
    final goalInset = w * 0.070;
    final blueL = w / 3;
    final blueR = 2 * w / 3;

    // Lines
    canvas.drawLine(Offset(goalInset, 0), Offset(goalInset, h), stroke(red, 3)); // goal line (left)
    canvas.drawLine(Offset(w - goalInset, 0), Offset(w - goalInset, h), stroke(red, 3)); // goal line (right)
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h), stroke(red, 3)); // center line
    canvas.drawLine(Offset(blueL, 0), Offset(blueL, h), stroke(blue, 5)); // blue lines
    canvas.drawLine(Offset(blueR, 0), Offset(blueR, h), stroke(blue, 5));

    // Center circle + dot
    final center = Offset(w / 2, h / 2);
    final centerR = h * 0.189;
    canvas.drawCircle(center, centerR, stroke(red, 2));
    canvas.drawCircle(center, h * 0.018, fill(red));

    // End-zone faceoff circles + single center dot
    final endR = h * 0.15;
    final xOff = w * 0.16;
    final yOff = h * 0.24;
    final endCenters = <Offset>[
      Offset(xOff, h / 2 - yOff),
      Offset(xOff, h / 2 + yOff),
      Offset(w - xOff, h / 2 - yOff),
      Offset(w - xOff, h / 2 + yOff),
    ];
    for (final c in endCenters) {
      canvas.drawCircle(c, endR, stroke(red, 2));
      canvas.drawCircle(c, h * 0.012, fill(red)); // one dot only
    }

    // Neutral-zone dots (red)
    final nzDx = _nzDotOffsetFromBlueFracW * w;
    final nzDy = _nzDotDyFracH * h;
    final neutralDots = <Offset>[
      Offset(blueL + nzDx, h / 2 - nzDy),
      Offset(blueL + nzDx, h / 2 + nzDy),
      Offset(blueR - nzDx, h / 2 - nzDy),
      Offset(blueR - nzDx, h / 2 + nzDy),
    ];
    for (final c in neutralDots) {
      canvas.drawCircle(c, h * 0.012, fill(red));
      canvas.drawCircle(c, h * 0.012, stroke(Colors.white, 1));
    }

    // Goal creases (filled light blue + outline)
    final creaseR = h * 0.11;
    final creaseFill = Paint()
      ..color = Colors.lightBlue.shade200
      ..style = PaintingStyle.fill;
    final creaseOutline = stroke(Colors.lightBlue, 3);

    // Left crease (opens toward center/right)
    final leftRect = Rect.fromCircle(center: Offset(goalInset, h / 2), radius: creaseR);
    canvas.drawArc(leftRect, -math.pi / 2, math.pi, true, creaseFill);
    canvas.drawArc(leftRect, -math.pi / 2, math.pi, false, creaseOutline);

    // Right crease (opens toward center/left)
    final rightRect = Rect.fromCircle(center: Offset(w - goalInset, h / 2), radius: creaseR);
    canvas.drawArc(rightRect, math.pi / 2, math.pi, true, creaseFill);
    canvas.drawArc(rightRect, math.pi / 2, math.pi, false, creaseOutline);

    // Shots (rendered as colored dots)
    for (final s in shots) {
      final px = s.x * w, py = s.y * h;
      final color = s.forUs
          ? (s.result == 'Goal'
              ? Colors.green
              : s.result == 'Saved'
                  ? Colors.blue
                  : s.result == 'Missed'
                      ? Colors.orange
                      : Colors.grey)
          : (s.result == 'Goal'
              ? Colors.deepPurple
              : s.result == 'Saved'
                  ? Colors.indigo
                  : s.result == 'Missed'
                      ? Colors.brown
                      : Colors.grey);
      final p = Offset(px, py);
      canvas.drawCircle(p, h * 0.018, fill(color));
      canvas.drawCircle(p, h * 0.018, stroke(Colors.white, 1));
    }
  }

  @override
  bool shouldRepaint(covariant FullRinkPainter old) => old.shots != shots;
}