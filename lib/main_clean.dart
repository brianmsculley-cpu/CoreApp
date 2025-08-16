import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'opponents_tab.dart';
import 'dart:math';
import 'dart:ui' as ui;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'roster_storage.dart';

void main() => runApp(const HockeyStatsApp());

class HockeyStatsApp extends StatelessWidget {
  const HockeyStatsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => SeasonState(),
      child: MaterialApp(
        title: 'Hockey Stats',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          useMaterial3: true,
        ),
        home: const HomeTabs(),
      ),
    );
  }
}

class HomeTabs extends StatefulWidget {
  const HomeTabs({super.key});

  @override
  State<HomeTabs> createState() => _HomeTabsState();
}

class _HomeTabsState extends State<HomeTabs> {
  int _currentIndex = 0;
  
  @override
  void initState() {
    super.initState();
    
    // Add some sample players and opponents for testing
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final seasonState = Provider.of<SeasonState>(context, listen: false);
      
      // Load any saved data
      await seasonState.load();
      
      // Add sample players if none exist
      if (seasonState.players.isEmpty) {
        try {
          seasonState.addPlayer(Player(name: 'John Smith', number: '19', position: 'Forward'));
          seasonState.addPlayer(Player(name: 'Alex Johnson', number: '88', position: 'Defense'));
          seasonState.addPlayer(Player(name: 'Mike Wilson', number: '31', position: 'Goalie'));
        } catch (e) {
          // Ignore if players already exist
        }
      }
      
      // Add sample opponent if none exist
      if (seasonState.opponents.isEmpty) {
        try {
          seasonState.addOpponent(Opponent(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            name: 'Rival Team',
            gamesPlayed: 0,
          ));
        } catch (e) {
          // Ignore if opponent already exists
        }
      }
    });
  }
  
  // Get the current team (for now, just returns all players)
  List<Player> _getCurrentTeam(SeasonState seasonState) {
    return seasonState.players;
  }
  
  // Get the current opponents
  List<Opponent> _getOpponents(SeasonState seasonState) {
    return seasonState.opponents;
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<SeasonState>(
      builder: (context, seasonState, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('Hockey Stats')),
          body: IndexedStack(
            index: _currentIndex,
            children: [
              RinkTab(season: seasonState, getCurrentTeam: () => _getCurrentTeam(seasonState)),
              RosterTab(season: seasonState, getCurrentTeam: () => _getCurrentTeam(seasonState)),
              OpponentsTab(seasonState: seasonState, getOpponents: () => _getOpponents(seasonState)),
              SeasonTab(season: seasonState, getCurrentTeam: () => _getCurrentTeam(seasonState)),
            ],
          ),
          bottomNavigationBar: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) => setState(() => _currentIndex = index),
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.sports_hockey), label: 'Rink'),
              BottomNavigationBarItem(icon: Icon(Icons.people), label: 'Roster'),
              BottomNavigationBarItem(icon: Icon(Icons.group), label: 'Opponents'),
              BottomNavigationBarItem(icon: Icon(Icons.analytics), label: 'Season'),
            ],
          ),
        );
      }
    );
    );
  }
}

class RinkTab extends StatefulWidget {
  final SeasonState season;
  final List<Player> Function() getCurrentTeam;
  
  const RinkTab({super.key, required this.season, required this.getCurrentTeam});
  
  @override
  State<RinkTab> createState() => _RinkTabState();
}

// Helper extension to show snackbar
extension ShowSnackBar on BuildContext {
  void showSnackBar({
    required String message,
    Color backgroundColor = Colors.black87,
  }) {
    ScaffoldMessenger.of(this).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
      ),
    );
  }
}

class _RinkTabState extends State<RinkTab> {
  final List<ShotPoint> _shots = [];
  int _period = 1;
  int _scoreUs = 0;
  int _scoreThem = 0;
  
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Scoreboard
        Card(
          margin: const EdgeInsets.all(8),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    const Text('US', style: TextStyle(fontWeight: FontWeight.bold)),
                    Text('$_scoreUs', style: Theme.of(context).textTheme.headlineMedium),
                  ],
                ),
                Column(
                  children: [
                    const Text('Period'),
                    Text('$_period', style: Theme.of(context).textTheme.headlineSmall),
                  ],
                ),
                Column(
                  children: [
                    const Text('THEM', style: TextStyle(fontWeight: FontWeight.bold)),
                    Text('$_scoreThem', style: Theme.of(context).textTheme.headlineMedium),
                  ],
                ),
              ],
            ),
          ),
        ),
        
        // Rink
        Expanded(
          child: GestureDetector(
            onTapDown: (details) => _onTapRink(
              details.localPosition,
              (context.findRenderObject() as RenderBox).size,
            ),
            child: Card(
              margin: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return CustomPaint(
                    size: Size(constraints.maxWidth, constraints.maxHeight),
                    painter: FullRinkPainter(_shots),
                  );
                },
              ),
            ),
          ),
        ),
        
        // Controls
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              FilledButton.icon(
                onPressed: _endPeriod,
                icon: const Icon(Icons.timer),
                label: const Text('End Period'),
              ),
              FilledButton.icon(
                onPressed: () => _logAdvancedStat(context),
                icon: const Icon(Icons.add_chart),
                label: const Text('Log Stat'),
              ),
            ],
          ),
        ),
      ],
    );
  }
  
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
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    
    if (ok == true) {
      setState(() {
        _shots.add(ShotPoint(
          x: nx,
          y: ny,
          result: result,
          forUs: forUs,
          timestamp: DateTime.now(),
        ));
        
        if (result == 'Goal') {
          if (forUs) {
            _scoreUs++;
          } else {
            _scoreThem++;
          }
        }
      });
    }
  }
  
  void _endPeriod() {
    setState(() {
      if (_period < 3) {
        _period++;
      } else {
        // TODO: Handle overtime or game end
        _period = 1;
        _scoreUs = 0;
        _scoreThem = 0;
        _shots.clear();
      }
    });
  }
  
  Future<void> _logAdvancedStat(BuildContext context) async {
    // Get a copy of the players list
    List<Player> get players => List.unmodifiable(widget.season.players);
    // Get a copy of the opponents list
    List<Opponent> get opponents => List.unmodifiable(widget.season.opponents);
    if (players.isEmpty) {
      if (!mounted) return;
      context.showSnackBar(message: 'No players in the roster');
      return;
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _PlayerSelectorDialog(players: players),
    );

    if (result != null) {
      final playerNumber = result['playerNumber'] as String;
      final statType = result['statType'] as String;
      
      widget.season.addPlayerStat(
        playerNumber: playerNumber,
        statType: statType,
        timestamp: DateTime.now(),
      );
      
      if (!mounted) return;
      context.showSnackBar(
        message: '${result['playerName']} - ${result['statLabel']} logged',
        backgroundColor: Colors.green,
      );
    }
  }
}

class _PlayerSelectorDialog extends StatefulWidget {
  final List<Player> players;
  
  const _PlayerSelectorDialog({required this.players});
  
  @override
  _PlayerSelectorDialogState createState() => _PlayerSelectorDialogState();
}

class _PlayerSelectorDialogState extends State<_PlayerSelectorDialog> {
  String? _selectedPlayer;
  String? _selectedStat;
  
  final List<String> _statTypes = [
    'Faceoff Win',
    'Faceoff Loss',
    'Blocked Shot',
    'Takeaway',
    'Giveaway',
    'Hit',
    'Penalty Taken',
    'Penalty Drawn',
  ];
  
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Log Advanced Stat'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Player Selection
            DropdownButtonFormField<String>(
              value: _selectedPlayer,
              decoration: const InputDecoration(
                labelText: 'Select Player',
                border: OutlineInputBorder(),
              ),
              items: widget.players.map((player) {
                return DropdownMenuItem(
                  value: player.number,
                  child: Text('${player.number}. ${player.name}'),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedPlayer = value;
                });
              },
              validator: (value) => value == null ? 'Please select a player' : null,
            ),
            
            const SizedBox(height: 16),
            
            // Stat Type Selection
            DropdownButtonFormField<String>(
              value: _selectedStat,
              decoration: const InputDecoration(
                labelText: 'Select Stat Type',
                border: OutlineInputBorder(),
              ),
              items: _statTypes.map((stat) {
                return DropdownMenuItem(
                  value: stat,
                  child: Text(stat),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedStat = value;
                });
              },
              validator: (value) => value == null ? 'Please select a stat type' : null,
            ),
            
            const SizedBox(height: 16),
            
            // Additional details based on stat type could be added here
            
            const SizedBox(height: 16),
            
            // Log Stat Button
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _selectedPlayer != null && _selectedStat != null
                    ? () {
                        final playerName = widget.players
                            .firstWhere((p) => p.number == _selectedPlayer)
                            .name;
                        Navigator.pop(context, {
                          'playerNumber': _selectedPlayer,
                          'playerName': playerName,
                          'stat': _selectedStat,
                          'timestamp': DateTime.now(),
                        });
                      }
                    : null,
                child: const Text('Log Stat'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class RosterTab extends StatelessWidget {
  final SeasonState season;
  final List<Player> Function() getCurrentTeam;
  
  const RosterTab({super.key, required this.season, required this.getCurrentTeam});
  
  @override
  Widget build(BuildContext context) {
    return Consumer<SeasonState>(
      builder: (context, seasonState, _) {
        return _RosterTabContent(season: seasonState);
      },
    );
  }
}

class _RosterTabContent extends StatefulWidget {
  final SeasonState season;
  
  const _RosterTabContent({required this.season});
  
  @override
  State<_RosterTabContent> createState() => _RosterTabState();
}

class _RosterTabState extends State<_RosterTabContent> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _numberController = TextEditingController();
  String? _selectedPosition;
  
  final List<String> _positions = ['Forward', 'Defense', 'Goalie'];
  
  @override
  void dispose() {
    _nameController.dispose();
    _numberController.dispose();
    super.dispose();
  }
  
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Add Player Form
        Card(
          margin: const EdgeInsets.all(8),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Add Player',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Player Name',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Please enter a name';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 1,
                        child: TextFormField(
                          controller: _numberController,
                          decoration: const InputDecoration(
                            labelText: 'Number',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.number,
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Enter #';
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          value: _selectedPosition,
                          decoration: const InputDecoration(
                            labelText: 'Position',
                            border: OutlineInputBorder(),
                          ),
                          items: _positions.map((position) {
                            return DropdownMenuItem(
                              value: position,
                              child: Text(position),
                            );
                          }).toList(),
                          onChanged: (value) {
                            setState(() {
                              _selectedPosition = value;
                            });
                          },
                          validator: (value) {
                            if (value == null) {
                              return 'Select position';
                            }
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _addPlayer,
                    child: const Text('Add Player'),
                  ),
                ],
              ),
            ),
          ),
        ),
        
        // Player List
        Expanded(
          child: _buildPlayerList(),
        ),
      ],
    );
  }
  
  Widget _buildPlayerList() {
    final players = widget.season.players;
    
    if (players.isEmpty) {
      return const Center(
        child: Text('No players added yet. Add players using the form above.'),
      );
    }
    
    return ListView.builder(
      itemCount: players.length,
      itemBuilder: (context, index) {
        final player = players[index];
        final stats = widget.season.getPlayerStats(player.number);
        
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: ExpansionTile(
            leading: CircleAvatar(
              child: Text(player.number),
            ),
            title: Text(player.name),
            subtitle: Text(player.position ?? 'No position'),
            children: [
              if (stats != null) ..._buildPlayerStats(stats),
              if (stats == null) const ListTile(
                title: Text('No stats recorded yet'),
              ),
              ButtonBar(
                children: [
                  TextButton(
                    onPressed: () => _editPlayer(player),
                    child: const Text('Edit'),
                  ),
                  TextButton(
                    onPressed: () => _deletePlayer(player),
                    child: const Text('Delete', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
  
  List<Widget> _buildPlayerStats(Map<String, dynamic> stats) {
    return [
      ListTile(
        title: const Text('Faceoffs'),
        trailing: Text('${stats['faceoffWins']}W - ${stats['faceoffLosses']}L'),
      ),
      ListTile(
        title: const Text('Blocked Shots'),
        trailing: Text('${stats['blockedShots']}'),
      ),
      ListTile(
        title: const Text('Takeaways / Giveaways'),
        trailing: Text('${stats['takeaways']} / ${stats['giveaways']}'),
      ),
      ListTile(
        title: const Text('Hits'),
        trailing: Text('${stats['hits']}'),
      ),
      ListTile(
        title: const Text('Penalties (Taken/Drawn)'),
        trailing: Text('${stats['penaltiesTaken']} / ${stats['penaltiesDrawn']}'),
      ),
    ];
  }
  
  void _addPlayer() {
    if (_formKey.currentState?.validate() ?? false) {
      try {
        final player = Player(
          name: _nameController.text,
          number: _numberController.text,
          position: _selectedPosition,
        );
        
        widget.season.addPlayer(player);
        
        setState(() {
          _nameController.clear();
          _numberController.clear();
          _selectedPosition = null;
        });
        
        // Close the keyboard
        FocusScope.of(context).unfocus();
        
        // Show success message
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Player added successfully')),
        );
      } catch (e) {
        // Show error message
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }
  
  void _editPlayer(Player player) {
    final oldNumber = player.number;
    _nameController.text = player.name;
    _numberController.text = player.number;
    _selectedPosition = player.position;
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Player'),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Player Name',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter a name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: TextFormField(
                      controller: _numberController,
                      decoration: const InputDecoration(
                        labelText: 'Number',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Enter #';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _selectedPosition,
                      decoration: const InputDecoration(
                        labelText: 'Position',
                        border: OutlineInputBorder(),
                      ),
                      items: _positions.map((position) {
                        return DropdownMenuItem(
                          value: position,
                          child: Text(position),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() {
                          _selectedPosition = value;
                        });
                      },
                      validator: (value) {
                        if (value == null) {
                          return 'Select position';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (_formKey.currentState?.validate() ?? false) {
                try {
                  final updatedPlayer = Player(
                    name: _nameController.text,
                    number: _numberController.text,
                    position: _selectedPosition,
                  );
                  
                  widget.season.updatePlayer(oldNumber, updatedPlayer);
                  
                  setState(() {
                    _nameController.clear();
                    _numberController.clear();
                    _selectedPosition = null;
                  });
                  
                  Navigator.pop(context);
                  
                  // Show success message
                  context.showSnackBar(
                    message: 'Player updated successfully',
                    backgroundColor: Colors.green,
                  );
                } catch (e) {
                  // Show error message
                  context.showSnackBar(
                    message: e.toString(),
                    backgroundColor: Colors.red,
                  );
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
  
  void _deletePlayer(Player player) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Player'),
        content: Text('Are you sure you want to delete ${player.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              try {
                widget.season.removePlayer(player.number);
                Navigator.pop(context);
                
                // Show success message
                context.showSnackBar(
                  message: '${player.name} deleted',
                  backgroundColor: Colors.green,
                );
              } catch (e) {
                Navigator.pop(context);
                
                // Show error message
                context.showSnackBar(
                  message: 'Error deleting player: ${e.toString()}',
                  backgroundColor: Colors.red,
                );
              }
            },
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class SeasonTab extends StatelessWidget {
  const SeasonTab({super.key});
  
  @override
  Widget build(BuildContext context) {
    final seasonState = Provider.of<SeasonState>(context, listen: true);
    final players = seasonState.players;
    
    if (players.isEmpty) {
      return const Center(
        child: Text('No players in the roster. Add players in the Roster tab.'),
      );
    }
        
        return ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: players.length,
          itemBuilder: (context, index) {
            final player = players[index];
            final stats = seasonState.getPlayerStats(player.number) ?? {};
            
            return Card(
              margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
              child: ExpansionTile(
                leading: CircleAvatar(child: Text(player.number)),
                title: Text(player.name),
                subtitle: Text(player.position ?? 'No position'),
                children: [
                  if (stats.isNotEmpty) ..._buildPlayerStats(stats),
                  if (stats.isEmpty) const ListTile(
                    title: Text('No stats recorded yet'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
  
  List<Widget> _buildPlayerStats(Map<String, dynamic> stats) {
    return [
      ListTile(
        title: const Text('Faceoffs'),
        trailing: Text('${stats['faceoffWins'] ?? 0}W - ${stats['faceoffLosses'] ?? 0}L'),
      ),
      ListTile(
        title: const Text('Blocked Shots'),
        trailing: Text('${stats['blockedShots'] ?? 0}'),
      ),
      ListTile(
        title: const Text('Takeaways / Giveaways'),
        trailing: Text('${stats['takeaways'] ?? 0} / ${stats['giveaways'] ?? 0}'),
      ),
      ListTile(
        title: const Text('Hits'),
        trailing: Text('${stats['hits'] ?? 0}'),
      ),
      ListTile(
        title: const Text('Penalties (Taken/Drawn)'),
        trailing: Text('${stats['penaltiesTaken'] ?? 0} / ${stats['penaltiesDrawn'] ?? 0}'),
      ),
    ];
  }
}

// SeasonState manages the app's state using a singleton pattern
class SeasonState extends ChangeNotifier {
  final List<Player> _players = [];
  final List<Opponent> _opponents = [];
  final Map<String, Map<String, dynamic>> _playerStats = {};
  
  // Create empty stats for a new player
  Map<String, dynamic> _createEmptyPlayerStats() {
    return {
      'goals': 0,
      'assists': 0,
      'shots': 0,
      'saves': 0,
      'faceoffWins': 0,
      'faceoffLosses': 0,
      'blockedShots': 0,
      'takeaways': 0,
      'giveaways': 0,
      'hits': 0,
      'penalties': 0,
      'plusMinus': 0,
      'penaltiesTaken': 0,
      'penaltiesDrawn': 0,
    };
  }
  
  // Getter for players list
  List<Player> get players => List.unmodifiable(_players);
  
  // Singleton pattern to access state from anywhere
  static final SeasonState _instance = SeasonState._internal();
  
  factory SeasonState() {
    return _instance;
  }
  
  SeasonState._internal();
  
  // Player management methods
  void addPlayer(Player player) {
    if (_players.any((p) => p.number == player.number)) {
      throw Exception('A player with number ${player.number} already exists');
    }
    _players.add(player);
    _playerStats[player.number] = _createEmptyPlayerStats();
    notifyListeners();
  }
  
  void updatePlayer(String oldNumber, Player updatedPlayer) {
    final index = _players.indexWhere((p) => p.number == oldNumber);
    if (index != -1) {
      // If number changed, update the stats map key
      if (oldNumber != updatedPlayer.number) {
        if (_players.any((p) => p.number == updatedPlayer.number && p.number != oldNumber)) {
          throw Exception('A player with number ${updatedPlayer.number} already exists');
        }
        _playerStats[updatedPlayer.number] = _playerStats[oldNumber] ?? _createEmptyPlayerStats();
        _playerStats.remove(oldNumber);
      }
      _players[index] = updatedPlayer;
      notifyListeners();
    }
  }
  
  void removePlayer(String playerNumber) {
    _players.removeWhere((p) => p.number == playerNumber);
    _playerStats.remove(playerNumber);
    notifyListeners();
  }
  
  // Opponent management methods
  void addOpponent(Opponent opponent) {
    if (_opponents.any((o) => o.id == opponent.id)) {
      throw Exception('Opponent with ID ${opponent.id} already exists');
    }
    _opponents.add(opponent);
    notifyListeners();
    _saveOpponents();
  }
  
  void updateOpponent(Opponent updatedOpponent) {
    final index = _opponents.indexWhere((o) => o.id == updatedOpponent.id);
    if (index == -1) {
      throw Exception('Opponent with ID ${updatedOpponent.id} not found');
    }
    _opponents[index] = updatedOpponent;
    notifyListeners();
    _saveOpponents();
  }
  
  Future<void> removeOpponent(String id) async {
    final index = _opponents.indexWhere((o) => o.id == id);
    if (index == -1) {
      throw Exception('Opponent with ID $id not found');
    }
    _opponents.removeAt(index);
    notifyListeners();
    await _saveOpponents();
  }
  
  // Save opponents to shared preferences
  Future<void> _saveOpponents() async {
    final prefs = await SharedPreferences.getInstance();
    final opponentsJson = _opponents.map((o) => o.toJson()).toList();
    await prefs.setString('opponents', jsonEncode(opponentsJson));
  }
  
  // Load opponents from shared preferences
  Future<void> _loadOpponents() async {
    final prefs = await SharedPreferences.getInstance();
    final opponentsJson = prefs.getString('opponents');
    if (opponentsJson != null) {
      try {
        final List<dynamic> decoded = jsonDecode(opponentsJson);
        _opponents.clear();
        _opponents.addAll(
          decoded.map((o) => Opponent.fromJson(Map<String, dynamic>.from(o))),
        );
        notifyListeners();
      } catch (e) {
        debugPrint('Error loading opponents: $e');
      }
    }
  }
  
  // Stats management methods will use the _createEmptyPlayerStats method above
  
  // Get all player stats
  Map<String, Map<String, dynamic>> getAllPlayerStats() {
    return Map.from(_playerStats);
  }
  
  // Add a player stat
  void _logAdvancedStat({
    required String playerNumber,
    required String statType,
    required DateTime timestamp,
  }) {
    // Initialize player stats if not exists
    if (!_playerStats.containsKey(playerNumber)) {
      _playerStats[playerNumber] = _createEmptyPlayerStats();
    }
    
    // Update the specific stat
    switch (statType) {
      case 'Faceoff Win':
        _playerStats[playerNumber]!['faceoffWins']++;
        break;
      case 'Faceoff Loss':
        _playerStats[playerNumber]!['faceoffLosses']++;
        break;
      case 'Blocked Shot':
        _playerStats[playerNumber]!['blockedShots']++;
        break;
      case 'Takeaway':
        _playerStats[playerNumber]!['takeaways']++;
        break;
      case 'Giveaway':
        _playerStats[playerNumber]!['giveaways']++;
        break;
      case 'Hit':
        _playerStats[playerNumber]!['hits']++;
        break;
      case 'Penalty Taken':
        _playerStats[playerNumber]!['penaltiesTaken']++;
        break;
      case 'Penalty Drawn':
        _playerStats[playerNumber]!['penaltiesDrawn']++;
        break;
    }
    
    notifyListeners();
  }
  
  // Get stats for a specific player
  Map<String, dynamic> getPlayerStats(String playerNumber) {
    if (!_playerStats.containsKey(playerNumber)) {
      _playerStats[playerNumber] = _createEmptyPlayerStats();
    }
    return _playerStats[playerNumber]!;
  }
  
  // Get all player stats
  Map<String, Map<String, dynamic>> getAllPlayerStats() {
    return Map.from(_playerStats);
  }
  
  @override
  Widget build(BuildContext context) {
    return Container();
  }
}

// Player model
class Player {
  final String name;
  final String number;
  final String? position;
  
  Player({
    required this.name,
    required this.number,
    this.position,
  });
  
  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'number': number,
      'position': position,
    };
  }
  
  factory Player.fromJson(Map<String, dynamic> json) {
    return Player(
      name: json['name'],
      number: json['number'],
      position: json['position'],
    );
  }
}

// Opponent model
class Opponent {
  final String id;
  final String name;
  final int gamesPlayed;
  
  Opponent({
    required this.id,
    required this.name,
    this.gamesPlayed = 0,
  });
  
  Opponent copyWith({
    String? id,
    String? name,
    int? gamesPlayed,
  }) {
    return Opponent(
      id: id ?? this.id,
      name: name ?? this.name,
      gamesPlayed: gamesPlayed ?? this.gamesPlayed,
    );
  }
  
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'gamesPlayed': gamesPlayed,
    };
  }
  
  factory Opponent.fromJson(Map<String, dynamic> json) {
    return Opponent(
      id: json['id'],
      name: json['name'],
      gamesPlayed: json['gamesPlayed'] ?? 0,
    );
  }
}

class ShotPoint {
  final double x;
  final double y;
  final String result; // 'Goal', 'Saved', 'Missed', 'Blocked'
  final bool forUs;
  final String? playerNumber;
  final String? assist1Number;
  final String? assist2Number;
  final String? goalieNumber;
  final String? zone; // 'slot', 'left', 'right', 'point', 'outside'
  final DateTime? timestamp;

  const ShotPoint({
    required this.x,
    required this.y,
    required this.result,
    required this.forUs,
    this.playerNumber,
    this.assist1Number,
    this.assist2Number,
    this.goalieNumber,
    this.zone,
    this.timestamp,
  });
}

class FullRinkPainter extends CustomPainter {
  final List<ShotPoint> shots;

  static const double _nzDotOffsetFromBlueFracW = 0.028;
  static const double _nzDotDyFracH = 0.20;

  const FullRinkPainter(this.shots);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    
    // Draw rink background
    final paint = Paint()
      ..color = const Color(0xFFF8F9FA)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, w, h),
        const Radius.circular(8),
      ),
      paint,
    );

    // Draw shots
    for (final shot in shots) {
      final color = _getShotColor(shot);
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      
      final x = shot.x * w;
      final y = shot.y * h;
      canvas.drawCircle(Offset(x, y), 6, paint);
      
      // Add a border for better visibility
      canvas.drawCircle(
        Offset(x, y),
        6,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  Color _getShotColor(ShotPoint shot) {
    switch (shot.result) {
      case 'Goal':
        return Colors.green;
      case 'Saved':
        return Colors.blue;
      case 'Missed':
        return Colors.orange;
      case 'Blocked':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  @override
  bool shouldRepaint(covariant FullRinkPainter old) => old.shots != shots;
}
