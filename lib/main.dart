import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:ftpconnect/ftpconnect.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: HomePage(),
  ));
}

// ---------- মডেল ----------
class Source {
  String name, type, host, user, pass, url;
  int port;
  bool locked;
  Source({
    required this.name,
    required this.type, // ftp | m3u
    this.host = '',
    this.port = 21,
    this.user = 'anonymous',
    this.pass = '',
    this.url = '',
    this.locked = false,
  });
  Map<String, dynamic> toJson() => {
        'name': name, 'type': type, 'host': host, 'port': port,
        'user': user, 'pass': pass, 'url': url, 'locked': locked,
      };
  factory Source.fromJson(Map<String, dynamic> j) => Source(
        name: j['name'], type: j['type'], host: j['host'] ?? '',
        port: j['port'] ?? 21, user: j['user'] ?? 'anonymous',
        pass: j['pass'] ?? '', url: j['url'] ?? '', locked: j['locked'] ?? false,
      );
}

Future<bool> askPin(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('pin');
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(saved == null ? 'নতুন PIN সেট করুন' : 'PIN দিন'),
      content: TextField(
        controller: c,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('বাতিল')),
        TextButton(
            onPressed: () async {
              if (saved == null && c.text.length >= 4) {
                await prefs.setString('pin', c.text);
                Navigator.pop(context, true);
              } else {
                Navigator.pop(context, saved == c.text);
              }
            },
            child: const Text('ঠিক আছে')),
      ],
    ),
  );
  return ok ?? false;
}

// ---------- হোম ----------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Source> sources = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getStringList('sources') ?? [];
    setState(() => sources = raw.map((e) => Source.fromJson(jsonDecode(e))).toList());
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('sources', sources.map((e) => jsonEncode(e.toJson())).toList());
  }

  Future<void> _open(Source s) async {
    if (s.locked && !await askPin(context)) return;
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => s.type == 'ftp' ? FtpBrowser(source: s) : ChannelList(source: s)),
    );
  }

  void _add() {
    String type = 'ftp';
    bool locked = false;
    final name = TextEditingController();
    final host = TextEditingController();
    final port = TextEditingController(text: '21');
    final user = TextEditingController(text: 'anonymous');
    final pass = TextEditingController();
    final url = TextEditingController();
    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('সোর্স যোগ করুন'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButton<String>(
                value: type,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'ftp', child: Text('FTP সার্ভার')),
                  DropdownMenuItem(value: 'm3u', child: Text('লাইভ টিভি (M3U লিংক)')),
                ],
                onChanged: (v) => setS(() => type = v!),
              ),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'নাম')),
              if (type == 'ftp') ...[
                TextField(controller: host, decoration: const InputDecoration(labelText: 'হোস্ট/IP')),
                TextField(controller: port, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'পোর্ট')),
                TextField(controller: user, decoration: const InputDecoration(labelText: 'ইউজারনেম')),
                TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'পাসওয়ার্ড')),
              ] else
                TextField(controller: url, decoration: const InputDecoration(labelText: 'M3U লিংক')),
              SwitchListTile(
                title: const Text('PIN লক (প্রাপ্তবয়স্কদের জন্য)'),
                value: locked,
                onChanged: (v) => setS(() => locked = v),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বাতিল')),
            TextButton(
              onPressed: () async {
                sources.add(Source(
                  name: name.text.isEmpty ? 'সোর্স' : name.text,
                  type: type,
                  host: host.text.trim(),
                  port: int.tryParse(port.text) ?? 21,
                  user: user.text,
                  pass: pass.text,
                  url: url.text.trim(),
                  locked: locked,
                ));
                await _save();
                setState(() {});
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('সেভ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('FTP Player')),
        floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.add)),
        body: sources.isEmpty
            ? const Center(child: Text('+ চাপ দিয়ে আপনার সার্ভার বা প্লেলিস্ট যোগ করুন'))
            : ListView.builder(
                itemCount: sources.length,
                itemBuilder: (_, i) {
                  final s = sources[i];
                  return ListTile(
                    leading: Icon(s.type == 'ftp' ? Icons.folder : Icons.live_tv),
                    title: Text(s.name),
                    subtitle: Text(s.type == 'ftp' ? '${s.host}:${s.port}' : s.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (s.locked) const Icon(Icons.lock, size: 18),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          sources.removeAt(i);
                          await _save();
                          setState(() {});
                        },
                      ),
                    ]),
                    onTap: () => _open(s),
                  );
                },
              ),
      );
}

// ---------- FTP ব্রাউজার ----------
const videoExt = ['mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', 'ts', 'm4v', 'mpg', 'mpeg'];

class FtpBrowser extends StatefulWidget {
  final Source source;
  const FtpBrowser({super.key, required this.source});
  @override
  State<FtpBrowser> createState() => _FtpBrowserState();
}

class _FtpBrowserState extends State<FtpBrowser> {
  late FTPConnect ftp;
  final List<String> path = [];
  List<FTPEntry> items = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    final s = widget.source;
    ftp = FTPConnect(s.host, port: s.port, user: s.user, pass: s.pass, timeout: 30);
    _connect();
  }

  Future<void> _connect() async {
    try {
      await ftp.connect();
      await _list();
    } catch (e) {
      setState(() { error = 'কানেক্ট করা যায়নি: $e'; loading = false; });
    }
  }

  Future<void> _list() async {
    setState(() => loading = true);
    try {
      final l = await ftp.listDirectoryContent();
      l.sort((a, b) {
        if (a.type != b.type) return a.type.toString().toLowerCase().contains('dir') ? -1 : 1;
        return (a.name ?? '').toLowerCase().compareTo((b.name ?? '').toLowerCase());
      });
      setState(() { items = l.where((e) => e.name != '.' && e.name != '..').toList(); loading = false; });
    } catch (e) {
      setState(() { error = '$e'; loading = false; });
    }
  }

  Future<void> _enter(String dir) async {
    await ftp.changeDirectory(dir);
    path.add(dir);
    await _list();
  }

  Future<bool> _up() async {
    if (path.isEmpty) return true;
    await ftp.changeDirectory('..');
    path.removeLast();
    await _list();
    return false;
  }

  String _urlFor(String file) {
    final s = widget.source;
    return Uri(
      scheme: 'ftp',
      userInfo: '${Uri.encodeComponent(s.user)}:${Uri.encodeComponent(s.pass)}',
      host: s.host,
      port: s.port,
      pathSegments: [...path, file],
    ).toString();
  }

  @override
  void dispose() {
    ftp.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: path.isEmpty,
        onPopInvokedWithResult: (didPop, _) async {
          if (!didPop) await _up();
        },
        child: Scaffold(
          appBar: AppBar(title: Text('${widget.source.name}/${path.join('/')}')),
          body: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(error!)))
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final e = items[i];
                        final name = e.name ?? '';
                        final isDir = e.type.toString().toLowerCase().contains('dir');
                        final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
                        final isVideo = videoExt.contains(ext);
                        return ListTile(
                          leading: Icon(isDir ? Icons.folder : isVideo ? Icons.movie : Icons.insert_drive_file),
                          title: Text(name),
                          enabled: isDir || isVideo,
                          onTap: () {
                            if (isDir) {
                              _enter(name);
                            } else {
                              Navigator.push(context, MaterialPageRoute(
                                builder: (_) => PlayerPage(url: _urlFor(name), title: name),
                              ));
                            }
                          },
                        );
                      },
                    ),
        ),
      );
}

// ---------- লাইভ টিভি (M3U) ----------
class Channel {
  final String name, url;
  Channel(this.name, this.url);
}

class ChannelList extends StatefulWidget {
  final Source source;
  const ChannelList({super.key, required this.source});
  @override
  State<ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends State<ChannelList> {
  List<Channel> all = [];
  String q = '';
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final r = await http.get(Uri.parse(widget.source.url)).timeout(const Duration(seconds: 30));
      final lines = const LineSplitter().convert(utf8.decode(r.bodyBytes, allowMalformed: true));
      final list = <Channel>[];
      String? name;
      for (final l in lines) {
        final t = l.trim();
        if (t.startsWith('#EXTINF')) {
          name = t.contains(',') ? t.substring(t.lastIndexOf(',') + 1).trim() : 'Channel';
        } else if (t.isNotEmpty && !t.startsWith('#')) {
          list.add(Channel(name ?? t, t));
          name = null;
        }
      }
      setState(() { all = list; loading = false; });
    } catch (e) {
      setState(() { error = 'প্লেলিস্ট লোড হয়নি: $e'; loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = all.where((c) => c.name.toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          decoration: InputDecoration(hintText: '${widget.source.name} - সার্চ', border: InputBorder.none),
          onChanged: (v) => setState(() => q = v),
        ),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? Center(child: Text(error!))
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) => ListTile(
                    leading: const Icon(Icons.tv),
                    title: Text(shown[i].name),
                    onTap: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => PlayerPage(url: shown[i].url, title: shown[i].name),
                    )),
                  ),
                ),
    );
  }
}

// ---------- প্লেয়ার ----------
class PlayerPage extends StatefulWidget {
  final String url, title;
  const PlayerPage({super.key, required this.url, required this.title});
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  // বড় বাফার: কম নেটে বারবার থেমে যাওয়া কমায়
  late final player = Player(configuration: const PlayerConfiguration(bufferSize: 128 * 1024 * 1024));
  late final controller = VideoController(player);

  @override
  void initState() {
    super.initState();
    player.open(Media(widget.url));
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(widget.title, maxLines: 1)),
        body: Center(child: Video(controller: controller)),
      );
}
