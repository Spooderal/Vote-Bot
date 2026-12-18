
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:audioplayers/audioplayers.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'map_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: HomePage(),
      debugShowCheckedModeBanner: false,
    );
  }
}

// IN-APP WEB PAGE
class WebViewPage extends StatefulWidget {
  final String url;
  final String title;

  const WebViewPage({
    super.key,
    required this.url,
    required this.title,
  });

  @override
  State<WebViewPage> createState() => _WebViewPageState();
}

class _WebViewPageState extends State<WebViewPage> {
  late final WebViewController controller;

  @override
  void initState() {
    super.initState();

    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
      ),
      body: WebViewWidget(controller: controller),
    );
  }
}

// HOME PAGE
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const FlutterSecureStorage secureStorage =
      FlutterSecureStorage();

  static const String apiKeyStorageName = 'earthmc_api_key';

  final AudioPlayer player = AudioPlayer();

  Timer? dataTimer;
  Timer? countdownTimer;

  bool muted = false;
  bool _isFetching = false;
  bool _keyLoaded = false;

  String? _apiKey;
  int? lastTriggeredValue;

  String voteText = 'Loading votes...';
  String playerText = 'Loading player count...';
  String queueText = 'Checking server status...';
  String resetText = 'Loading reset timers...';

  final TextEditingController searchController =
      TextEditingController();

  String? searchedPlayer;
  bool? isOnline;

  List<String> currentOnlinePlayers = [];

  @override
  void initState() {
    super.initState();

    dataTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => fetchData(),
    );

    countdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => updateResetTimers(),
    );

    loadApiKey();
    updateResetTimers();
  }

  // LOAD SAVED API KEY
  Future<void> loadApiKey() async {
    try {
      final savedKey = await secureStorage.read(
        key: apiKeyStorageName,
      );

      if (!mounted) return;

      setState(() {
        _apiKey = savedKey?.trim();
        _keyLoaded = true;
      });

      if (_apiKey == null || _apiKey!.isEmpty) {
        setState(() {
          voteText = 'API key required';
          playerText = '';
          queueText =
              'Tap the key icon above to add your EarthMC API key.';
        });
        return;
      }

      fetchData();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _keyLoaded = true;
        voteText = 'Could not load API key';
        playerText = '';
        queueText = e.toString();
      });
    }
  }

  // API KEY SETTINGS
  Future<void> showApiKeyDialog() async {
    final controller = TextEditingController(
      text: _apiKey ?? '',
    );

    bool obscureKey = true;

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('EarthMC API Key'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Enter your personal EarthMC API key. '
                    'It will be saved securely on this device.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    obscureText: obscureKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'API key',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscureKey
                              ? Icons.visibility
                              : Icons.visibility_off,
                        ),
                        onPressed: () {
                          setDialogState(() {
                            obscureKey = !obscureKey;
                          });
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Create your key in Minecraft using '
                    '/api key create.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext, '');
                  },
                  child: const Text('Remove key'),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(
                      dialogContext,
                      controller.text.trim(),
                    );
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    controller.dispose();

    if (result == null || !mounted) return;

    try {
      if (result.isEmpty) {
        await secureStorage.delete(
          key: apiKeyStorageName,
        );

        if (!mounted) return;

        setState(() {
          _apiKey = null;
          voteText = 'API key required';
          playerText = '';
          queueText =
              'Tap the key icon above to add your EarthMC API key.';
          currentOnlinePlayers.clear();
          isOnline = null;
        });

        return;
      }

      await secureStorage.write(
        key: apiKeyStorageName,
        value: result,
      );

      if (!mounted) return;

      setState(() {
        _apiKey = result;
        voteText = 'Connecting to EarthMC...';
        playerText = '';
        queueText = 'Checking API key...';
      });

      await fetchData();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save API key: $e'),
        ),
      );
    }
  }

  // API REQUEST WITH AUTHENTICATION
  Future<dynamic> getApiJson(Uri uri) async {
    if (_apiKey == null || _apiKey!.isEmpty) {
      throw Exception('No API key has been saved.');
    }

    final response = await http
        .get(
          uri,
          headers: {
            'Authorization': 'Bearer $_apiKey',
            'Accept': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode == 401) {
      throw Exception(
        'EarthMC rejected your API key. Check that it is correct.',
      );
    }

    if (response.statusCode == 429) {
      throw Exception(
        'EarthMC rate limit reached. Please wait.',
      );
    }

    if (response.statusCode != 200) {
      throw Exception(
        'EarthMC API error: HTTP ${response.statusCode}',
      );
    }

    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw Exception(
        'EarthMC returned an invalid response.',
      );
    }
  }

  // FETCH EARTHMC DATA
  Future<void> fetchData() async {
    if (!_keyLoaded || _isFetching) return;

    if (_apiKey == null || _apiKey!.isEmpty) {
      if (!mounted) return;

      setState(() {
        voteText = 'API key required';
        playerText = '';
        queueText =
            'Tap the key icon above to add your EarthMC API key.';
      });

      return;
    }

    _isFetching = true;

    try {
      final dynamic data = await getApiJson(
        Uri.parse('https://api.earthmc.net/v4/'),
      );

      final dynamic onlineData = await getApiJson(
        Uri.parse('https://api.earthmc.net/v4/online'),
      );

      if (data is! Map ||
          data['voteParty'] is! Map ||
          data['stats'] is! Map) {
        throw Exception('Unexpected response from EarthMC.');
      }

      final List<dynamic> players =
          onlineData is Map && onlineData['players'] is List
              ? onlineData['players'] as List<dynamic>
              : <dynamic>[];

      final List<String> updatedOnlinePlayers = [];

      for (final p in players) {
        if (p is Map && p['name'] != null) {
          updatedOnlinePlayers.add(
            p['name'].toString().toLowerCase(),
          );
        }
      }

      final voteParty = data['voteParty'] as Map;
      final stats = data['stats'] as Map;

      final int remaining =
          (voteParty['numRemaining'] as num).toInt();

      final int onlinePlayers =
          (stats['numOnlinePlayers'] as num).toInt();

      final int maxPlayers =
          (stats['maxPlayers'] as num).toInt();

      final int slotsLeft = maxPlayers - onlinePlayers;

      if (!muted && lastTriggeredValue != remaining) {
        try {
          if (remaining == 1000) {
            await player.play(
              AssetSource('sounds/1000.wav'),
            );
          } else if (remaining == 500) {
            await player.play(
              AssetSource('sounds/500.wav'),
            );
          } else if (remaining == 100) {
            await player.play(
              AssetSource('sounds/100.wav'),
            );
          } else if (remaining == 0) {
            await player.play(
              AssetSource('sounds/0.wav'),
            );
          }
        } catch (e) {
          debugPrint('Sound playback error: $e');
        }

        lastTriggeredValue = remaining;
      }

      if (!mounted) return;

      setState(() {
        currentOnlinePlayers = updatedOnlinePlayers;

        if (searchedPlayer != null) {
          isOnline = currentOnlinePlayers.contains(
            searchedPlayer!.toLowerCase(),
          );
        }

        voteText = 'Votes remaining: $remaining';

        playerText =
            'Players online: $onlinePlayers / $maxPlayers';

        queueText = slotsLeft > 0
            ? '$slotsLeft slots free'
            : 'SERVER FULL / Queue likely active';
      });
    } catch (e) {
      debugPrint('FETCH ERROR: $e');

      if (!mounted) return;

      setState(() {
        voteText = 'API error';
        playerText = '';
        queueText =
            e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      _isFetching = false;
    }
  }

  // VOTE RESET COUNTDOWNS
  void updateResetTimers() {
    final now = DateTime.now().toUtc();

    // Midnight UTC: MinecraftServers.org and Minerank
    final midnightReset = DateTime.utc(
      now.year,
      now.month,
      now.day + 1,
    );

    // 5:00 am UTC: Minecraft-MP.com
    var minecraftMpReset = DateTime.utc(
      now.year,
      now.month,
      now.day,
      5,
    );

    // If today's reset has passed, use tomorrow's.
    if (!now.isBefore(minecraftMpReset)) {
      minecraftMpReset = minecraftMpReset.add(
        const Duration(days: 1),
      );
    }

    String format(Duration d) {
      String two(int n) => n.toString().padLeft(2, '0');

      return '${two(d.inHours)}:'
          '${two(d.inMinutes % 60)}:'
          '${two(d.inSeconds % 60)}';
    }

    if (!mounted) return;

    setState(() {
      resetText =
          'Vote reset countdowns (UTC):\n\n'
          'MinecraftServers.org: '
          '${format(midnightReset.difference(now))}\n\n'
          'Minerank: '
          '${format(midnightReset.difference(now))}\n\n'
          'Minecraft-MP.com: '
          '${format(minecraftMpReset.difference(now))}';
    });
  }

  // PLAYER SEARCH
  void searchPlayer(String value) {
    final name = value.trim();

    if (name.isEmpty) return;

    setState(() {
      searchedPlayer = name;

      isOnline = currentOnlinePlayers.contains(
        name.toLowerCase(),
      );
    });
  }

  // OPEN VOTING PAGE INSIDE APP
  void openVotePage(String url, String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => WebViewPage(
          url: url,
          title: title,
        ),
      ),
    );
  }

  // VOTING LINK CARD
  Widget voteLinkCard({
    required String title,
    required String url,
    required String subtitle,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: 20,
        vertical: 5,
      ),
      child: ListTile(
        leading: const Icon(
          Icons.how_to_vote,
          size: 28,
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.open_in_new),
        onTap: () => openVotePage(url, title),
      ),
    );
  }

  @override
  void dispose() {
    dataTimer?.cancel();
    countdownTimer?.cancel();
    searchController.dispose();
    player.dispose();
    super.dispose();
  }

  // MAIN APP INTERFACE
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('EarthMC Unofficial App'),
        actions: [
          IconButton(
            tooltip: 'API key settings',
            icon: const Icon(Icons.key),
            onPressed: showApiKeyDialog,
          ),
          IconButton(
            tooltip: 'Map',
            icon: const Icon(Icons.map),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const MapPage(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: muted ? 'Unmute sounds' : 'Mute sounds',
            icon: Icon(
              muted ? Icons.volume_off : Icons.volume_up,
            ),
            onPressed: () {
              setState(() {
                muted = !muted;
              });
            },
          ),
        ],
      ),

      body: SingleChildScrollView(
        child: Center(
          child: Column(
            children: [
              const SizedBox(height: 20),

              Text(
                voteText,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 20),

              Text(
                playerText,
                textAlign: TextAlign.center,
              ),

              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Text(
                  queueText,
                  textAlign: TextAlign.center,
                ),
              ),

              const SizedBox(height: 20),

              Text(
                resetText,
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 25),

              // VOTING SECTION
              const Text(
                'Vote for EarthMC',
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 5),

              const Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 25,
                ),
                child: Text(
                  'Vote on all three websites to earn '
                  'your daily gold crates!',
                  textAlign: TextAlign.center,
                ),
              ),

              const SizedBox(height: 10),

              voteLinkCard(
                title: 'MinecraftServers.org',
                subtitle: 'Vote for EarthMC',
                url: 'https://minecraftservers.org/vote/383495',
              ),

              voteLinkCard(
                title: 'Minecraft-MP.com',
                subtitle: 'Vote for EarthMC',
                url: 'https://minecraft-mp.com/server/332214/vote/',
              ),

              voteLinkCard(
                title: 'Minerank',
                subtitle: 'Vote for EarthMC',
                url: 'https://www.minerank.com/earthmc/vote',
              ),

              // VOTE DISCLAIMER
              Card(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest,
                margin: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'IMPORTANT: You must be online on '
                          'the EarthMC server when voting to '
                          'receive your gold crate. Make sure '
                          'you are in-game before submitting '
                          'your votes!',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 25),

              // PLAYER SEARCH
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                ),
                child: TextField(
                  controller: searchController,
                  decoration: const InputDecoration(
                    labelText: 'Search player',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.search),
                  ),
                  onSubmitted: searchPlayer,
                ),
              ),

              const SizedBox(height: 15),

              if (searchedPlayer != null)
                Text(
                  isOnline == null
                      ? '$searchedPlayer status unknown'
                      : isOnline == true
                          ? '🟢 $searchedPlayer is ONLINE'
                          : '🔴 $searchedPlayer is OFFLINE',
                  style: const TextStyle(fontSize: 20),
                ),

              const SizedBox(height: 25),

              // RULES AND DOCS
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: () {
                      openVotePage(
                        'https://earthmc.net/docs/rules',
                        'Rules',
                      );
                    },
                    child: const Text('Rules'),
                  ),

                  const SizedBox(width: 15),

                  ElevatedButton(
                    onPressed: () {
                      openVotePage(
                        'https://earthmc.net/docs',
                        'Docs',
                      );
                    },
                    child: const Text('Docs'),
                  ),
                ],
              ),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

