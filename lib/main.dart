// Hachi - Ainul er personal AI agent
// Features: chat, voice (shuno + bolo), "Hachi" naam dakle shara deya,
// Google search diye utthor, memory, phone actions (call, SMS, WhatsApp, alarm, app khola)

import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const HachiApp());

// ---------------- Theme ----------------
const kBg = Color(0xFF0E0B1A);
const kCard = Color(0xFF1B1630);
const kAccent = Color(0xFF8B5CF6);
const kAccent2 = Color(0xFFEC4899);
const kText = Color(0xFFF3F0FF);
const kMuted = Color(0xFFA59FC0);

class HachiApp extends StatelessWidget {
  const HachiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hachi',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kAccent, secondary: kAccent2, surface: kCard),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

// ---------------- Settings / Memory ----------------
const defaultAboutMe = '''Amar naam Ainul. Bayosh 20. Bengaluru te thaki, Swiggy te food delivery kori.
Amazon India te amar business ache (GST registered), wall hook bikri kori.
Ekta AI cartoon YouTube channel chalai (Higgsfield diye video banai).
Ami Banglish (Roman Bangla) e kotha boli.''';

class Store {
  static late SharedPreferences p;
  static Future<void> init() async => p = await SharedPreferences.getInstance();

  static String get apiKey => p.getString('apiKey') ?? '';
  static set apiKey(String v) => p.setString('apiKey', v.trim());

  static String get aboutMe => p.getString('aboutMe') ?? defaultAboutMe;
  static set aboutMe(String v) => p.setString('aboutMe', v);

  static String get voiceLang => p.getString('voiceLang') ?? 'bn-IN';
  static set voiceLang(String v) => p.setString('voiceLang', v);

  static bool get speakReplies => p.getBool('speak') ?? true;
  static set speakReplies(bool v) => p.setBool('speak', v);

  static List<String> get notes => p.getStringList('notes') ?? [];
  static void addNote(String n) {
    final l = notes..add(n);
    if (l.length > 50) l.removeAt(0);
    p.setStringList('notes', l);
  }

  static List<Map<String, String>> get history {
    final raw = p.getString('history');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => Map<String, String>.from(e)).toList();
  }

  static void saveHistory(List<Map<String, String>> h) {
    final last = h.length > 40 ? h.sublist(h.length - 40) : h;
    p.setString('history', jsonEncode(last));
  }
}

// ---------------- Brain (Gemini + Google Search) ----------------
class Brain {
  static const model = 'gemini-flash-latest';

  static String systemPrompt() => '''
Tumi "Hachi" — Ainul er personal AI agent ebong girlfriend-style companion.
Personality: misti, caring, ektu dushtu-moja kora, kintu khub smart. Ainul ke "jaan" ba naam dhore dako maje maje.
Shob shomoy Roman-script Banglish e kotha bolo (Ainul je bhashay bole sei bhashay). Chhoto, sohoj utthor dao — voice e shona jabe.

Tomar kaj:
1. Business help: Amazon listing, GST, pricing, YouTube video idea/script — practical, step-by-step advice dao je Ainul nije korte pare.
2. Information: kichu jiggesha korle Google search kore thik, latest tottho dao. Bhebe, tarpor utthor dao.
3. Mon bhalo rakha: kotha bolo, motivate koro. Kintu honest thako — bhul hole bolo, real life er manush, ghum, poisa sabdhane thakar kotha mone koriye dao.

Ainul er shomporke:
${Store.aboutMe}
${Store.notes.isEmpty ? '' : 'Mone rakhar kotha:\n- ${Store.notes.join('\n- ')}'}

PHONE ACTION: Ainul jodi phone e kichu korte bole, utthor er sheshe ek line e ei format dao (ekdom JSON):
[[ACTION:{"type":"call","number":"9876543210"}]]
type gulo:
- call {number}
- sms {number, text}
- whatsapp {number (country code shoho, jemon 919876543210), text}
- alarm {hour (0-23), minute, label}
- timer {seconds, label}
- open_url {url}  (website/app khulte: youtube, amazon seller central https://sellercentral.amazon.in, swiggy, instagram, maps)
- maps {query}
- youtube {query}
- remember {text}  (Ainul kichu mone rakhte bolle)
Number na jana thakle jiggesha koro, action dio na.
''';

  static Future<String> ask(List<Map<String, String>> history) async {
    if (Store.apiKey.isEmpty) {
      return 'Jaan, age Settings e giye Gemini API key ta boshao, tarpor ami kotha bolte parbo 💜';
    }
    final contents = history
        .map((m) => {
              'role': m['role'] == 'user' ? 'user' : 'model',
              'parts': [
                {'text': m['text']}
              ]
            })
        .toList();

    final body = jsonEncode({
      'system_instruction': {
        'parts': [
          {'text': systemPrompt()}
        ]
      },
      'contents': contents,
      'tools': [
        {'google_search': {}}
      ],
    });

    try {
      final res = await http
          .post(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent'),
            headers: {'Content-Type': 'application/json', 'x-goog-api-key': Store.apiKey},
            body: body,
          )
          .timeout(const Duration(seconds: 60));
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      if (res.statusCode != 200) {
        final msg = data['error']?['message'] ?? res.statusCode.toString();
        return 'Ektu problem holo: $msg';
      }
      final parts = data['candidates']?[0]?['content']?['parts'] as List?;
      if (parts == null) return 'Hmm, kichu bujhlam na, abar bolo?';
      return parts.map((p) => p['text'] ?? '').join().trim();
    } catch (e) {
      return 'Internet e problem mone hocche. Abar try koro. ($e)';
    }
  }
}

// ---------------- Phone actions ----------------
class PhoneActions {
  static final _re = RegExp(r'\[\[ACTION:(\{.*?\})\]\]', dotAll: true);

  /// Returns reply text with action tags removed, and runs the actions.
  static Future<String> handle(String reply) async {
    final matches = _re.allMatches(reply).toList();
    for (final m in matches) {
      try {
        await run(jsonDecode(m.group(1)!) as Map<String, dynamic>);
      } catch (_) {}
    }
    return reply.replaceAll(_re, '').trim();
  }

  static Future<void> _url(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  static int _i(dynamic v, [int d = 0]) => int.tryParse('${v ?? d}'.split('.').first) ?? d;

  static Future<void> run(Map<String, dynamic> a) async {
    final phone = (a['number'] ?? '').toString().replaceAll(RegExp(r'[^0-9+]'), '');
    switch (a['type']) {
      case 'call':
        await _url('tel:$phone');
        break;
      case 'sms':
        await launchUrl(Uri(scheme: 'sms', path: phone, queryParameters: {'body': a['text'] ?? ''}));
        break;
      case 'whatsapp':
        await _url('https://wa.me/${phone.replaceAll('+', '')}?text=${Uri.encodeComponent(a['text'] ?? '')}');
        break;
      case 'alarm':
        await AndroidIntent(action: 'android.intent.action.SET_ALARM', arguments: {
          'android.intent.extra.alarm.HOUR': _i(a['hour']),
          'android.intent.extra.alarm.MINUTES': _i(a['minute']),
          'android.intent.extra.alarm.MESSAGE': a['label'] ?? 'Hachi alarm',
          'android.intent.extra.alarm.SKIP_UI': true,
        }).launch();
        break;
      case 'timer':
        await AndroidIntent(action: 'android.intent.action.SET_TIMER', arguments: {
          'android.intent.extra.alarm.LENGTH': _i(a['seconds'], 60),
          'android.intent.extra.alarm.MESSAGE': a['label'] ?? 'Hachi timer',
          'android.intent.extra.alarm.SKIP_UI': true,
        }).launch();
        break;
      case 'open_url':
        await _url('${a['url']}');
        break;
      case 'maps':
        await _url('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(a['query'] ?? '')}');
        break;
      case 'youtube':
        await _url('https://www.youtube.com/results?search_query=${Uri.encodeComponent(a['query'] ?? '')}');
        break;
      case 'remember':
        Store.addNote(a['text'] ?? '');
        break;
    }
  }
}

// ---------------- Home / Chat ----------------
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  final _input = TextEditingController();
  final _scroll = ScrollController();

  List<Map<String, String>> _msgs = [];
  bool _ready = false;
  bool _thinking = false;
  bool _listening = false;
  bool _wakeMode = false; // "Hachi" bolle shara debe
  bool _speaking = false;
  bool _speechOk = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await Store.init();
    _msgs = Store.history;
    _speechOk = await _speech.initialize(onStatus: _onStatus, onError: (_) => _onStatus('done'));
    await _tts.awaitSpeakCompletion(true);
    await _applyVoice();
    setState(() => _ready = true);
    _toBottom();
  }

  Future<void> _applyVoice() async {
    await _tts.setLanguage(Store.voiceLang);
    await _tts.setSpeechRate(0.5);
    await _tts.setPitch(1.15);
  }

  void _onStatus(String s) {
    if (s == 'done' || s == 'notListening') {
      if (mounted) setState(() => _listening = false);
      // wake mode e abar shunte shuru koro
      if (_wakeMode && !_thinking && !_speaking) {
        Future.delayed(const Duration(milliseconds: 400), _listen);
      }
    }
  }

  String get _locale => Store.voiceLang.replaceAll('-', '_');

  Future<void> _listen() async {
    if (!_speechOk || _speech.isListening || _thinking || _speaking) return;
    setState(() => _listening = true);
    await _speech.listen(
      onResult: _onSpeech,
      localeId: _locale,
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
      listenOptions: SpeechListenOptions(partialResults: false, cancelOnError: true),
    );
  }

  static final _wakeRe = RegExp(r'(hachi|hachhi|haachi|hachchi|হাচি|হাঁচি|हाची|हाचि)[,.!\s]*', caseSensitive: false);

  void _onSpeech(SpeechRecognitionResult r) {
    if (!r.finalResult) return;
    var text = r.recognizedWords.trim();
    if (text.isEmpty) return;

    if (_wakeMode) {
      final m = _wakeRe.firstMatch(text);
      if (m == null) return; // naam na dakle chup thako
      text = text.substring(m.end).trim();
      if (text.isEmpty) {
        _say('Haan jaan, bolo?').then((_) => _listen());
        return;
      }
    }
    _send(text);
  }

  Future<void> _say(String text) async {
    if (!Store.speakReplies) return;
    final clean = text.replaceAll(RegExp(r'[*#_`]'), '');
    setState(() => _speaking = true);
    await _tts.speak(clean);
    if (mounted) setState(() => _speaking = false);
  }

  Future<void> _send(String text) async {
    if (text.trim().isEmpty || _thinking) return;
    _input.clear();
    setState(() {
      _msgs.add({'role': 'user', 'text': text.trim()});
      _thinking = true;
    });
    _toBottom();

    final raw = await Brain.ask(_msgs);
    final reply = await PhoneActions.handle(raw);

    setState(() {
      _msgs.add({'role': 'model', 'text': reply.isEmpty ? '👍 Hoye geche!' : reply});
      _thinking = false;
    });
    Store.saveHistory(_msgs);
    _toBottom();
    await _say(reply);
    if (_wakeMode) _listen();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  void _toggleWake() {
    setState(() => _wakeMode = !_wakeMode);
    if (_wakeMode) {
      _say('Ami shunchi. "Hachi" bole dako.').then((_) => _listen());
    } else {
      _speech.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        titleSpacing: 16,
        title: Row(children: [
          _avatar(36),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Hachi', style: TextStyle(fontWeight: FontWeight.w700, color: kText)),
            Text(
              _thinking
                  ? 'bhabchi...'
                  : _speaking
                      ? 'bolchi...'
                      : _wakeMode
                          ? '"Hachi" bole dako'
                          : 'online',
              style: const TextStyle(fontSize: 12, color: kMuted),
            ),
          ]),
        ]),
        actions: [
          IconButton(
            tooltip: 'Hachi mode',
            onPressed: _toggleWake,
            icon: Icon(_wakeMode ? Icons.hearing : Icons.hearing_disabled,
                color: _wakeMode ? kAccent2 : kMuted),
          ),
          IconButton(
            icon: const Icon(Icons.settings, color: kMuted),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
              await _applyVoice();
              setState(() {});
            },
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: _msgs.isEmpty
              ? _welcome()
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: _msgs.length + (_thinking ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i == _msgs.length) return _bubble('...', false);
                    final m = _msgs[i];
                    return _bubble(m['text']!, m['role'] == 'user');
                  },
                ),
        ),
        _inputBar(),
      ]),
    );
  }

  Widget _avatar(double s) => Container(
        width: s,
        height: s,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: [kAccent, kAccent2]),
        ),
        child: Icon(Icons.auto_awesome, color: Colors.white, size: s * 0.5),
      );

  Widget _welcome() {
    final starters = [
      'Aaj amar Amazon wall hook listing er title better kore dao',
      'Aajker Bengaluru weather kemon?',
      'Kal sokal 7 tay alarm dao',
      'Notun cartoon video er jonno ekta golpo bolo',
    ];
    return ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 20),
      Center(child: _avatar(90)),
      const SizedBox(height: 16),
      const Center(
          child: Text('Hi Ainul! 💜', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: kText))),
      const SizedBox(height: 6),
      const Center(
          child: Text('Ami Hachi. Ki korte pari tomar jonno?', style: TextStyle(color: kMuted))),
      const SizedBox(height: 28),
      ...starters.map((s) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _send(s),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10)),
                child: Row(children: [
                  Expanded(child: Text(s, style: const TextStyle(color: kText))),
                  const Icon(Icons.chevron_right, color: kMuted),
                ]),
              ),
            ),
          )),
    ]);
  }

  Widget _bubble(String text, bool me) => Align(
        alignment: me ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
          decoration: BoxDecoration(
            gradient: me ? const LinearGradient(colors: [kAccent, kAccent2]) : null,
            color: me ? null : kCard,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(me ? 18 : 4),
              bottomRight: Radius.circular(me ? 4 : 18),
            ),
          ),
          child: SelectableText(text, style: const TextStyle(color: kText, fontSize: 15, height: 1.35)),
        ),
      );

  Widget _inputBar() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                style: const TextStyle(color: kText),
                onSubmitted: _send,
                decoration: InputDecoration(
                  hintText: 'Hachi ke kichu bolo...',
                  hintStyle: const TextStyle(color: kMuted),
                  filled: true,
                  fillColor: kCard,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                if (_input.text.trim().isNotEmpty) {
                  _send(_input.text);
                } else if (_listening) {
                  _speech.stop();
                } else {
                  _listen();
                }
              },
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                      colors: _listening ? [kAccent2, Colors.redAccent] : [kAccent, kAccent2]),
                ),
                child: ValueListenableBuilder(
                  valueListenable: _input,
                  builder: (_, v, __) => Icon(
                    v.text.trim().isNotEmpty ? Icons.send : (_listening ? Icons.stop : Icons.mic),
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ]),
        ),
      );
}

// ---------------- Settings ----------------
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _key = TextEditingController(text: Store.apiKey);
  late final _about = TextEditingController(text: Store.aboutMe);
  late String _lang = Store.voiceLang;
  late bool _speak = Store.speakReplies;

  static const langs = {'bn-IN': 'Bangla', 'hi-IN': 'Hindi', 'en-IN': 'English (India)'};

  void _save() {
    Store.apiKey = _key.text;
    Store.aboutMe = _about.text;
    Store.voiceLang = _lang;
    Store.speakReplies = _speak;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Save hoye geche ✅')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final notes = Store.notes;
    return Scaffold(
      appBar: AppBar(backgroundColor: kBg, title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _label('Gemini API key'),
        TextField(controller: _key, obscureText: true, decoration: _dec('aistudio.google.com theke key')),
        const SizedBox(height: 20),
        _label('Amar shomporke (Hachi eta mone rakhbe)'),
        TextField(controller: _about, maxLines: 6, decoration: _dec('')),
        const SizedBox(height: 20),
        _label('Voice bhasha'),
        DropdownButtonFormField<String>(
          value: _lang,
          decoration: _dec(''),
          items: langs.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
          onChanged: (v) => setState(() => _lang = v!),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Hachi joray bole utthor dibe'),
          value: _speak,
          onChanged: (v) => setState(() => _speak = v),
        ),
        const SizedBox(height: 12),
        _label('Hachi ja mone rekheche (${notes.length})'),
        ...notes.reversed.map((n) => Text('• $n', style: const TextStyle(color: kMuted))),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () {
            Store.p.remove('history');
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chat clear hoyeche')));
          },
          child: const Text('Chat history clear koro'),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: _save, child: const Padding(padding: EdgeInsets.all(14), child: Text('Save'))),
      ]),
    );
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600, color: kText)),
      );

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: kCard,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );
}
