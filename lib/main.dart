import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'firebase_options.dart';
import 'package:excel/excel.dart' as ex;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:win_toast/win_toast.dart';

//
// NOTIFICHE UNIVERSALI (ANDROID, iOS, WEB PWA, WINDOWS)
//
// --- 1. SERVIZIO NOTIFICHE E ALLARMI (COMPLETO) ---
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _androidChannel = AndroidNotificationChannel(
    'studio_amodeo',
    'Allarmi Studio Amodeo',
    description: 'Notifiche e promemoria di Studio Amodeo',
    importance: Importance.max,
    playSound: true,
  );

  // --- 1. INIZIALIZZAZIONE ---
  static Future<void> init() async {
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Europe/Rome'));
    } catch (e) {
      debugPrint('Errore timezone: $e');
    }

    // Supporto specifico per Windows
    if (!kIsWeb && Platform.isWindows) {
      try {
        // Usiamo (WinToast.instance as dynamic) per ingannare l'analizzatore del Mac
        final dynamic winToast = WinToast.instance; 
        await winToast.initialize(
          aumId: 'StudioAmodeo.Gestionale.Notifiche',
          displayName: 'Studio Amodeo',
          clsid: '{B0C181AF-FC9C-4165-8B2D-1BDF5F0F06A8}',
        );
      } catch (e) {
        debugPrint('Errore WinToast Init: $e');
      }
    }

    const AndroidInitializationSettings androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings darwinInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _plugin.initialize(
      const InitializationSettings(android: androidInit, iOS: darwinInit, macOS: darwinInit),
      onDidReceiveNotificationResponse: (resp) {
        debugPrint("Notifica cliccata: ${resp.payload}");
      },
    );

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.createNotificationChannel(_androidChannel);
  }

  // --- 2. PERMESSI WEB ---
  static Future<void> requestWebPermissions() async {
    if (!kIsWeb) return;
    try {
      FirebaseMessaging messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await messaging.getToken();
      debugPrint("Token Web FCM: $token");
    } catch (e) {
      debugPrint("Errore permessi web: $e");
    }
  }

  // --- 3. NOTIFICA ISTANTANEA (WINDOWS + MOBILE) ---
static Future<void> showInstant(String titolo, String corpo) async {
    // Gestione Windows
    if (!kIsWeb && Platform.isWindows) {
      try {
        final dynamic winToast = WinToast.instance;
        
        // Invece di ToastType.text02, usiamo l'indice o un cast dinamico totale
        // Questo trucco impedisce al Mac di cercare la parola "ToastType"
        final dynamic tipoLayout = (WinToast.instance as dynamic).typeText02; 

        await winToast.showToast(
          type: tipoLayout ?? 0, // Se non lo trova mette 0 come fallback
          title: titolo,
          subtitle: corpo,
        );
        return;
      } catch (e) {
        debugPrint("Errore WinToast Show: $e");
      }
    }

    // Gestione Android, iOS, macOS (codice esistente)
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _androidChannel.id, _androidChannel.name,
        channelDescription: _androidChannel.description,
        importance: Importance.max, priority: Priority.high, playSound: true,
      ),
      iOS: const DarwinNotificationDetails(),
      macOS: const DarwinNotificationDetails(),
    );
    await _plugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000, 
      titolo, 
      corpo, 
      details
    );
  }

  // --- 4. PROGRAMMAZIONE NOTIFICHE ---
  static Future<void> scheduleNotification(int id, String titolo, String corpo, DateTime data) async {
    if (kIsWeb) return;
    try {
      final tzDate = tz.TZDateTime.from(data, tz.local);
      await _plugin.zonedSchedule(
        id, titolo, corpo, tzDate,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _androidChannel.id, _androidChannel.name,
            importance: Importance.max, priority: Priority.high, playSound: true,
          ),
          iOS: const DarwinNotificationDetails(),
          macOS: const DarwinNotificationDetails(),
        ),
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint("Errore schedule: $e");
    }
  }

  // --- 5. SINCRONIZZAZIONE SCADENZE ---
  static Future<void> syncAllAlarms({String? profileFilter}) async {
    if (kIsWeb) return;
    try {
      await _plugin.cancelAll();
      final now = DateTime.now();
      final snap = await FirebaseFirestore.instance
          .collection('scadenze')
          .where('completata', isEqualTo: false)
          .get();

      for (var doc in snap.docs) {
        final data = doc.data();
        if (data.containsKey('data')) {
          final dt = (data['data'] as Timestamp).toDate();
          if (dt.isAfter(now)) {
            await scheduleNotification(
              doc.id.hashCode, 
              "Scadenza Studio",
              "${data['titolo'] ?? 'Scadenza'} - ${data['cliente'] ?? 'Cliente'}", 
              dt,
            );
          }
        }
      }
    } catch (e) {
      debugPrint("Errore Sync: $e");
    }
  }

  static Future<void> testNotification() async {
    await showInstant("Test Notifica", "Le notifiche di Studio Amodeo funzionano correttamente.");
  }
}

// --- GESTIONE MESSAGGI BACKGROUND ---
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

// --- 3. MAIN (PUNTO DI PARTENZA) ---
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  await NotificationService.init();
  
  if (kIsWeb) await NotificationService.requestWebPermissions();

  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    NotificationService.showInstant(
      message.notification?.title ?? "Notifica", 
      message.notification?.body ?? ""
    );
  });

  runApp(const StudioAmodeoApp());
}

// --- 4. CLASSE PRINCIPALE (MATERIAL APP) ---
class StudioAmodeoApp extends StatelessWidget {
  const StudioAmodeoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Studio Amodeo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const AuthWrapper(),
    );
  }
}

// --- 5. AUTH WRAPPER (LOGICA DI ACCESSO) ---
class AuthWrapper extends StatelessWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasData) return const HomePage();
        return const LoginPage();
      },
    );
  }
}

// --- 6. PAGINA DI LOGIN ---
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _loading = false;

  Future<void> _login() async {
    if (_email.text.isEmpty || _pass.text.isEmpty) return;
    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: _email.text.trim(), password: _pass.text.trim());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Errore: $e")));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(30),
          child: Column(
            children: [
              const Icon(Icons.account_balance, size: 80, color: Colors.blue),
              const SizedBox(height: 20),
              TextField(controller: _email, decoration: const InputDecoration(labelText: "Email Studio", border: OutlineInputBorder())),
              const SizedBox(height: 15),
              TextField(controller: _pass, decoration: const InputDecoration(labelText: "Password", border: OutlineInputBorder()), obscureText: true),
              const SizedBox(height: 20),
              _loading ? const CircularProgressIndicator() : ElevatedButton(onPressed: _login, child: const Text("ACCEDI")),
            ],
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _currentIndex = 0;
  String currentProfile = "Studio";
  bool _initialized = false;

  bool get isAdmin =>
      FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com";

  @override
  void initState() {
    super.initState();
    _setInitialProfile();
  }

  void _setInitialProfile() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      if (user.email == "ro.amodeo@gmail.com") {
        currentProfile = "Studio";
      } else {
        var doc = await FirebaseFirestore.instance
            .collection('utenti')
            .doc(user.email)
            .get();
        if (doc.exists) {
          var data = doc.data() as Map<String, dynamic>;
          setState(() => currentProfile =
              data.containsKey('nome') ? data['nome'] : "Dipendente");
        }
      }
    }
    setState(() => _initialized = true);
    await NotificationService.syncAllAlarms(profileFilter: currentProfile);
  }

  void _mostraMenuImpostazioni() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            const ListTile(
              title: Text("IMPOSTAZIONI",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active, color: Colors.blue),
              title: const Text("Test Notifica"),
              onTap: () async {
                Navigator.pop(ctx);
                await NotificationService.testNotification();
              },
            ),
            ListTile(
              leading: const Icon(Icons.sync, color: Colors.green),
              title: const Text("Sincronizza Allarmi"),
              onTap: () async {
                Navigator.pop(ctx);
                await NotificationService.syncAllAlarms(profileFilter: currentProfile);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text("Allarmi sincronizzati con successo.")));
              },
            ),
            if (isAdmin)
              ListTile(
                leading: const Icon(Icons.chat, color: Colors.indigo),
                title: const Text("Chat Staff"),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _currentIndex = 2);
                },
              ),
            const Divider(),
            if (isAdmin)
              ListTile(
                leading: const Icon(Icons.delete_forever, color: Colors.red),
                title: const Text("Reset Totale (Svuota Firebase)",
                    style: TextStyle(color: Colors.red)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confermaReset();
                },
              ),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.orange),
              title: const Text("Logout"),
              onTap: () async {
                Navigator.pop(ctx);
                await FirebaseAuth.instance.signOut();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _confermaReset() {
    showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text("RESET DEFINITIVO"),
              content: const Text(
                  "Stai per cancellare ogni dato dal database Firebase e notifiche locali. "
                  "Questa azione non e' reversibile. Continuare?"),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text("Annulla")),
                ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                    onPressed: () async {
                      final collections = [
                        'clienti',
                        'scadenze',
                        'sezioni',
                        'utenti',
                        'documenti',
                        'chat_rooms'
                      ];
                      for (var coll in collections) {
                        final snaps = await FirebaseFirestore.instance
                            .collection(coll)
                            .get();
                        for (var doc in snaps.docs) {
                          await doc.reference.delete();
                        }
                      }
                      await NotificationService.syncAllAlarms();
                      await FirebaseAuth.instance.signOut();
                      if (context.mounted) {
                      Navigator.pop(ctx);
  }
                    },
                    child: const Text("SI, RESETTA TUTTO",
                        style: TextStyle(color: Colors.white))),
              ],
            ));
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final List<Widget> pages = [
      ClientiPage(currentProfile: currentProfile),
      CalendarioRiepilogo(currentProfile: currentProfile),
      SezioneChatLista(currentProfile: currentProfile),
      if (isAdmin) const GestioneAdminPage() else const SizedBox(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text("Profilo: $currentProfile"),
        actions: [
          IconButton(
              icon: const Icon(Icons.settings, color: Colors.blueGrey),
              onPressed: _mostraMenuImpostazioni),
        ],
      ),
      body: Column(
        children: [
          if (isAdmin && _currentIndex == 0) _buildBarraProfili(),
          const Divider(height: 1),
          Expanded(child: pages[_currentIndex]),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        items: [
          const BottomNavigationBarItem(
              icon: Icon(Icons.folder_shared), label: "Clienti"),
          const BottomNavigationBarItem(
              icon: Icon(Icons.calendar_month), label: "Scadenze"),
          BottomNavigationBarItem(
              icon: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('chat_rooms')
                    .where('unseen_by', arrayContains: currentProfile)
                    .snapshots(),
                builder: (context, snap) {
                  bool hasNew = snap.hasData && snap.data!.docs.isNotEmpty;
                  return Stack(children: [
                    const Icon(Icons.chat),
                    if (hasNew)
                      const Positioned(
                          right: 0,
                          top: 0,
                          child: Icon(Icons.circle, color: Colors.red, size: 10)),
                  ]);
                },
              ),
              label: "Chat"),
          if (isAdmin)
            const BottomNavigationBarItem(
                icon: Icon(Icons.admin_panel_settings), label: "Gestione")
        ],
      ),
    );
  }

  Widget _buildBarraProfili() {
    return Container(
      height: 90,
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox();
          var docs = snap.data!.docs.toList();
          docs.sort((a, b) {
            var dataA = a.data() as Map<String, dynamic>;
            var dataB = b.data() as Map<String, dynamic>;
            String nA = dataA['nome']?.toString().toLowerCase() ?? "";
            String nB = dataB['nome']?.toString().toLowerCase() ?? "";
            return nA.compareTo(nB);
          });
          return ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildAvatar("Studio", "Studio"),
              _buildAvatar("Roberto", "Roberto"),
              ...docs.map((u) {
                String nome = (u.data() as Map<String, dynamic>)['nome'] ?? "";
                return _buildAvatar(nome, nome);
              })
            ],
          );
        },
      ),
    );
  }

  Widget _buildAvatar(String label, String value) {
    bool isMe = currentProfile == value;
    return GestureDetector(
      onTap: () => setState(() => currentProfile = value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(
          children: [
            CircleAvatar(
              backgroundColor: isMe ? Colors.blue : Colors.blue.shade100,
              child: Text(label.isNotEmpty ? label[0].toUpperCase() : "?",
                  style: TextStyle(
                      color: isMe ? Colors.white : Colors.black,
                      fontWeight: FontWeight.bold)),
            ),
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: isMe ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}

//
// CHAT PERSONA-A-PERSONA (CON APERTURA FILE)
//
//
// CHAT PERSONA-A-PERSONA (CON APERTURA FILE)
//
class SezioneChatLista extends StatelessWidget {
  final String currentProfile;
  const SezioneChatLista({super.key, required this.currentProfile});

  String getRoomId(String a, String b) {
    var list = [a, b]..sort();
    return "room_${list[0]}_${list[1]}".replaceAll(' ', '_');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        List<String> nomi = ["Roberto"];
        for (var u in snap.data!.docs) {
          var nome = (u.data() as Map<String, dynamic>)['nome'];
          if (nome != currentProfile) nomi.add(nome);
        }
        nomi = nomi.toSet().toList();
        nomi.remove(currentProfile);

        return ListView(
          children: nomi.map((altro) {
            String roomId = getRoomId(currentProfile, altro);
            return StreamBuilder<DocumentSnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('chat_rooms')
                  .doc(roomId)
                  .snapshots(),
              builder: (context, snapRoom) {
                bool unseen = false;
                if (snapRoom.hasData && snapRoom.data!.exists) {
                  var d = snapRoom.data!.data() as Map;
                  if ((d['unseen_by'] ?? []).contains(currentProfile)) {
                    unseen = true;
                  }
                }
                return ListTile(
                    leading: CircleAvatar(
                        backgroundColor: Colors.blue.shade100,
                        child: Text(altro.isNotEmpty ? altro[0] : "?")),
                    title: Text(altro,
                        style: TextStyle(
                            fontWeight:
                                unseen ? FontWeight.bold : FontWeight.normal)),
                    trailing: unseen
                        ? const Icon(Icons.circle, color: Colors.red, size: 10)
                        : null,
                    onTap: () {
                      FirebaseFirestore.instance
                          .collection('chat_rooms')
                          .doc(roomId)
                          .set({
                        'unseen_by': FieldValue.arrayRemove([currentProfile])
                      }, SetOptions(merge: true));

                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => PaginaChatDettaglio(
                                  miaIdentita: currentProfile,
                                  identitaAltro: altro,
                                  roomId: roomId)));
                    });
              },
            );
          }).toList(),
        );
      },
    );
  }
}

class PaginaChatDettaglio extends StatefulWidget {
  final String miaIdentita;
  final String identitaAltro;
  final String roomId;
  const PaginaChatDettaglio(
      {super.key,
      required this.miaIdentita,
      required this.identitaAltro,
      required this.roomId});
  @override
  State<PaginaChatDettaglio> createState() => _PaginaChatDettaglioState();
}

class _PaginaChatDettaglioState extends State<PaginaChatDettaglio> {
  final _msg = TextEditingController();

  void _invia(String testo, {bool isFile = false, String? fileBytes, String? fileName}) {
    if (testo.trim().isEmpty && !isFile) return;
    FirebaseFirestore.instance
        .collection('chat_rooms')
        .doc(widget.roomId)
        .collection('messages')
        .add({
      'mittente': widget.miaIdentita,
      'testo': testo,
      'isFile': isFile,
      'fileBytes': fileBytes,
      'fileName': fileName,
      'data': FieldValue.serverTimestamp()
    });
    FirebaseFirestore.instance
        .collection('chat_rooms')
        .doc(widget.roomId)
        .set({
      'last_msg': testo,
      'unseen_by': [widget.identitaAltro]
    }, SetOptions(merge: true));
    _msg.clear();
  }

 Future<void> _apriFile(String? bytesB64, String? fileName) async {
    if (bytesB64 == null || fileName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("File non disponibile")));
      return;
    }
    try {
      Uint8List bytes = base64Decode(bytesB64);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);
      await OpenFilex.open(file.path);
    } catch (e) {
      if (!mounted) return; // Aggiunto controllo sicurezza
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Errore apertura: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.identitaAltro)),
      body: Column(children: [
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('chat_rooms')
                .doc(widget.roomId)
                .collection('messages')
                .orderBy('data', descending: true)
                .snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const SizedBox();
              var msgs = snap.data!.docs;
              return ListView.builder(
                reverse: true,
                itemCount: msgs.length,
                itemBuilder: (context, i) {
                  var d = msgs[i].data() as Map<String, dynamic>;
                  bool isMe = d['mittente'] == widget.miaIdentita;
                  bool isFile = d['isFile'] ?? false;

                  return GestureDetector(
                    onLongPress: () {
                      showDialog(
                          context: context,
                          builder: (ctx) => AlertDialog(
                                title: const Text("Elimina messaggio?"),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text("Annulla")),
                                  ElevatedButton(
                                      onPressed: () {
                                        msgs[i].reference.delete();
                                        Navigator.pop(ctx);
                                      },
                                      child: const Text("Elimina"))
                                ],
                              ));
                    },
                    onTap: isFile
                        ? () => _apriFile(d['fileBytes'], d['fileName'])
                        : null,
                    child: Align(
                      alignment:
                          isMe ? Alignment.centerRight : Alignment.centerLeft,
                      child: Card(
                        color: isMe ? Colors.blue.shade50 : Colors.grey.shade100,
                        margin: const EdgeInsets.all(5),
                        child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isFile)
                                  const Icon(Icons.attach_file,
                                      size: 16, color: Colors.blue),
                                const SizedBox(width: 4),
                                Flexible(
                                    child: Text(d['testo'] ?? "",
                                        style: TextStyle(
                                            color: isFile ? Colors.blue : Colors.black,
                                            decoration: isFile
                                                ? TextDecoration.underline
                                                : TextDecoration.none))),
                              ],
                            )),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            IconButton(
                icon: const Icon(Icons.attach_file),
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(withData: true);
                  if (r != null && r.files.first.bytes != null) {
                    String b64 = base64Encode(r.files.first.bytes!);
                    _invia("Allegato: ${r.files.first.name}",
                        isFile: true,
                        fileBytes: b64,
                        fileName: r.files.first.name);
                  }
                }),
            Expanded(
                child: TextField(
                    controller: _msg,
                    decoration: const InputDecoration(
                      hintText: "Scrivi...",
                      border: OutlineInputBorder(),
                      isDense: true,
                    ))),
            IconButton(
                icon: const Icon(Icons.send),
                onPressed: () => _invia(_msg.text))
          ]),
        )
      ]),
    );
  }
}

//
// CLIENTI PAGE
//
class ClientiPage extends StatefulWidget {
  final String currentProfile;
  const ClientiPage({super.key, required this.currentProfile});
  @override
  State<ClientiPage> createState() => _ClientiPageState();
}

class _ClientiPageState extends State<ClientiPage> {
  String search = "";

  @override
  Widget build(BuildContext context) {
    bool isAdminProfile =
        widget.currentProfile == "Studio" || widget.currentProfile == "Roberto";

    return Scaffold(
      body: Column(
        children: [
          Padding(
              padding: const EdgeInsets.all(10),
              child: TextField(
                decoration: const InputDecoration(
                    hintText: "Cerca Cliente...",
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder()),
                onChanged: (v) => setState(() => search = v.toLowerCase()),
              )),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection('sezioni').snapshots(),
                builder: (context, sezSnap) {
                  if (!sezSnap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  var visibili = sezSnap.data!.docs.where((s) {
                    final d = s.data() as Map<String, dynamic>;
                    return isAdminProfile ||
                        (d['assegnatoA'] ?? "Tutti") == widget.currentProfile ||
                        d['assegnatoA'] == "Tutti";
                  }).map((s) => s['cliente_id']?.toString() ?? "").toSet();

                  return StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance.collection('clienti').snapshots(),
                    builder: (context, cliSnap) {
                      if (!cliSnap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      var docs = cliSnap.data!.docs.where((c) {
                        final data = c.data() as Map<String, dynamic>;
                        final nome = (data['nome'] ?? "").toString().toLowerCase();
                        return (isAdminProfile || visibili.contains(c.id)) &&
                            nome.contains(search);
                      }).toList()
                        ..sort((a, b) => (a['nome'] ?? '')
                            .toString()
                            .toLowerCase()
                            .compareTo((b['nome'] ?? '').toString().toLowerCase()));

                      return GridView.builder(
                        padding: const EdgeInsets.all(10),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                childAspectRatio: 1.2,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10),
                        itemCount: docs.length,
                        itemBuilder: (context, i) {
                          var data = docs[i].data() as Map<String, dynamic>;
                          var nomeC = data['nome'] ?? "Senza Nome";
                          return GestureDetector(
                              onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (ctx) => DettaglioClienteTab(
                                            clienteId: docs[i].id,
                                            clienteNome: nomeC,
                                            currentProfile: widget.currentProfile,
                                          ))),
                              child: Card(
                                elevation: 4,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.folder,
                                        size: 50, color: Colors.orangeAccent),
                                    const SizedBox(height: 10),
                                    Text(nomeC,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ));
                        },
                      );
                    },
                  );
                }),
          ),
        ],
      ),
    );
  }
}

//
// DETTAGLIO CLIENTE
//
class DettaglioClienteTab extends StatelessWidget {
  final String clienteId;
  final String clienteNome;
  final String currentProfile;
  const DettaglioClienteTab(
      {super.key,
      required this.clienteId,
      required this.clienteNome,
      required this.currentProfile});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(clienteNome),
            actions: [
              IconButton(
                  icon: const Icon(Icons.home),
                  onPressed: () => Navigator.of(context)
                      .popUntil((route) => route.isFirst)),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(icon: Icon(Icons.folder_copy), text: "DOCUMENTI"),
                Tab(icon: Icon(Icons.folder_special), text: "CARTELLE"),
              ],
            ),
          ),
          body: TabBarView(children: [
            SezioneArchivioDocumenti(clienteId: clienteId),
            CartellePage(
                clienteId: clienteId,
                clienteNome: clienteNome,
                currentProfile: currentProfile)
          ]),
        ));
  }
}

//
// SEZIONE DOCUMENTI CLIENTE
//
class SezioneArchivioDocumenti extends StatelessWidget {
  final String clienteId;
  const SezioneArchivioDocumenti({super.key, required this.clienteId});

  Future<void> _apriDocumento(BuildContext context, String? bytesB64, String? fileName) async {
    if (bytesB64 == null || fileName == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text("File non disponibile")));
      return;
    }
    try {
      Uint8List bytes = base64Decode(bytesB64);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);
      await OpenFilex.open(file.path);
    } catch (e) {
      if (!context.mounted) return; // Corretto per StatelessWidget
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Errore apertura: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
          child: const Icon(Icons.upload_file),
          onPressed: () async {
            final result = await FilePicker.platform.pickFiles(withData: true);
            if (result != null) {
              await FirebaseFirestore.instance.collection('documenti').add({
                'clienteId': clienteId,
                'nomeFile': result.files.single.name,
                'bytes': base64Encode(result.files.single.bytes ?? []),
                'data': FieldValue.serverTimestamp()
              });
            }
          }),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('documenti')
            .where('clienteId', isEqualTo: clienteId)
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const SizedBox();
          var docs = snap.data!.docs;
          return ListView.builder(
              itemCount: docs.length,
              itemBuilder: (context, i) {
                var d = docs[i].data() as Map<String, dynamic>;
                return ListTile(
                    leading: const Icon(Icons.insert_drive_file, color: Colors.blue),
                    title: Text(d['nomeFile'] ?? ""),
                    subtitle: const Text("Tocca per aprire"),
                    onTap: () => _apriDocumento(context, d['bytes'], d['nomeFile']),
                    trailing: IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => docs[i].reference.delete()));
              });
        },
      ),
    );
  }
}

//
// CARTELLE (con toggle notifiche per dipendenti)
//
//
// CARTELLE (con toggle notifiche per dipendenti)
//
class CartellePage extends StatefulWidget {
  final String clienteId, clienteNome, currentProfile;
  const CartellePage(
      {super.key,
      required this.clienteId,
      required this.clienteNome,
      required this.currentProfile});
  @override
  State<CartellePage> createState() => _CartellePageState();
}

class _CartellePageState extends State<CartellePage> {
  String search = "";
  
  @override
  Widget build(BuildContext context) {
    bool isAdminReal =
        FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com";
    bool isAdminProfile =
        widget.currentProfile == "Studio" || widget.currentProfile == "Roberto";

    return Scaffold(
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(10),
            child: TextField(
                decoration: const InputDecoration(
                    hintText: "Cerca Cartella...",
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder()),
                onChanged: (v) => setState(() => search = v.toLowerCase()))),
        Expanded(
            child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('sezioni')
              .where('cliente_id', isEqualTo: widget.clienteId)
              .snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            var docs = snap.data!.docs.where((d) {
              var data = d.data() as Map<String, dynamic>;
              var ass = data['assegnatoA'] ?? "Tutti";
              String nome = (data['nome'] ?? "").toString().toLowerCase();
              return (isAdminProfile || ass == widget.currentProfile || ass == "Tutti") &&
                  nome.contains(search);
            }).toList()
              ..sort((a, b) => (a['nome'] ?? "")
                  .toString()
                  .toLowerCase()
                  .compareTo((b['nome'] ?? "").toString().toLowerCase()));
            return ListView.builder(
              itemCount: docs.length,
              itemBuilder: (context, i) {
                var d = docs[i].data() as Map<String, dynamic>;
                bool notif = d['notifiche'] ?? true;
                String assegnato = d['assegnatoA'] ?? 'Tutti';

                bool canToggleNotif = isAdminReal ||
                    assegnato == widget.currentProfile ||
                    assegnato == 'Tutti';

                return Card(
                    child: ListTile(
                        leading: GestureDetector(
                          onTap: canToggleNotif
                              ? () async {
                                  await docs[i].reference.update({'notifiche': !notif});
                                  await NotificationService.syncAllAlarms(
                                      profileFilter: widget.currentProfile);
                                 if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                     content: Text(notif ? "Notifiche disattivate" : "Notifiche attivate"),
                                    ),
                                  );
                                }
                                }
                              : null,
                          child: Icon(
                              notif ? Icons.notifications_active : Icons.notifications_off,
                              color: notif ? Colors.green : Colors.grey),
                        ),
                        title: Text(d['nome'] ?? 'Senza Nome'),
                        subtitle: Text("Assegnato: $assegnato"),
                        trailing: isAdminReal
                            ? IconButton(
                                icon: const Icon(Icons.edit),
                                onPressed: () => _dialogModifica(context, docs[i]))
                            : null,
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => TasksPage(
                                      sezioneId: docs[i].id,
                                      sezioneNome: d['nome'] ?? "",
                                      clienteNome: widget.clienteNome,
                                      currentProfile: widget.currentProfile,
                                    )))));
              },
            );
          },
        ))
      ]),
      floatingActionButton: isAdminProfile
          ? FloatingActionButton(
              onPressed: () => _dialogNuova(context),
              child: const Icon(Icons.create_new_folder))
          : null,
    );
  }

  void _dialogNuova(BuildContext context) {
    final nome = TextEditingController();
    String? staff = "Tutti";
    bool notif = true;

    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, setDS) {
              return AlertDialog(
                title: const Text("Nuova Cartella"),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: nome,
                      decoration: const InputDecoration(labelText: "Nome Cartella")),
                  const SizedBox(height: 10),
                  StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
                      builder: (context, snap) {
                        List<DropdownMenuItem<String>> items = [
                          const DropdownMenuItem(value: "Nessuno", child: Text("Nessuno")),
                          const DropdownMenuItem(value: "Tutti", child: Text("Tutti")),
                          const DropdownMenuItem(value: "Roberto", child: Text("Roberto")),
                        ];
                        if (snap.hasData) {
                          for (var u in snap.data!.docs) {
                            var data = u.data() as Map<String, dynamic>;
                            String n = data['nome'] ?? "Staff";
                            items.add(DropdownMenuItem(value: n, child: Text(n)));
                          }
                        }
                        return DropdownButton<String>(
                          isExpanded: true,
                          value: staff,
                          hint: const Text("Assegna a..."),
                          items: items,
                          onChanged: (v) => setDS(() => staff = v),
                        );
                      }),
                  SwitchListTile(
                    title: const Text("Notifiche attive"),
                    value: notif,
                    onChanged: (v) => setDS(() => notif = v),
                  )
                ]),
                actions: [
                  ElevatedButton(
                      onPressed: () {
                        FirebaseFirestore.instance.collection('sezioni').add({
                          'nome': nome.text,
                          'cliente_id': widget.clienteId,
                          'cliente_nome': widget.clienteNome,
                          'assegnatoA': staff ?? "Tutti",
                          'notifiche': notif
                        });
                        Navigator.pop(ctx);
                      },
                      child: const Text("CREA"))
                ],
              );
            }));
  }

  void _dialogModifica(BuildContext context, QueryDocumentSnapshot doc) {
    var data = doc.data() as Map<String, dynamic>;
    final nome = TextEditingController(text: data['nome'] ?? "");
    String? staff = data['assegnatoA'] ?? "Tutti";
    bool notif = data['notifiche'] ?? true;

    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, setDS) {
              return AlertDialog(
                title: const Text("Modifica Cartella"),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: nome,
                      decoration: const InputDecoration(labelText: "Nome Cartella")),
                  StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
                      builder: (context, snap) {
                        List<DropdownMenuItem<String>> items = [
                          const DropdownMenuItem(value: "Nessuno", child: Text("Nessuno")),
                          const DropdownMenuItem(value: "Tutti", child: Text("Tutti")),
                          const DropdownMenuItem(value: "Roberto", child: Text("Roberto")),
                        ];
                        if (snap.hasData) {
                          for (var u in snap.data!.docs) {
                            var d = u.data() as Map<String, dynamic>;
                            String n = d['nome'] ?? "Staff";
                            items.add(DropdownMenuItem(value: n, child: Text(n)));
                          }
                        }
                        bool exists = items.any((item) => item.value == staff);
                        if (!exists) staff = "Tutti";

                        return DropdownButton<String>(
                          isExpanded: true,
                          value: staff,
                          onChanged: (v) => setDS(() => staff = v),
                          items: items,
                        );
                      }),
                  SwitchListTile(
                      title: const Text("Notifiche attive"),
                      value: notif,
                      onChanged: (v) => setDS(() => notif = v)),
                ]),
                actions: [
                  TextButton(
                      onPressed: () async {
                        await doc.reference.delete();
                        if (context.mounted) {
                        Navigator.pop(ctx);
                        }
                      },
                      child: const Text("ELIMINA", style: TextStyle(color: Colors.red))),
                  ElevatedButton(
                      onPressed: () async {
                        await doc.reference.update({
                          'nome': nome.text,
                          'assegnatoA': staff,
                          'notifiche': notif
                        });
                        if (context.mounted) {
                        Navigator.pop(ctx);
                        }
                      },
                      child: const Text("SALVA"))
                ],
              );
            }));
  }
}

//
// TASKS/RATEIZZI
//
class TasksPage extends StatefulWidget {
  final String sezioneId, sezioneNome, clienteNome, currentProfile;
  const TasksPage(
      {super.key,
      required this.sezioneId,
      required this.sezioneNome,
      required this.clienteNome,
      required this.currentProfile});
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> with SingleTickerProviderStateMixin {
  late TabController _tab;
  String search = "";
  
  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
  }

  Future<void> _exportExcel(List<QueryDocumentSnapshot> docs) async {
    if (docs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Nessuna rata da esportare.")));
      return;
    }

    final excel = ex.Excel.createExcel();
    excel.delete('Sheet1');
    final sheet = excel['Rateizzi'];

    sheet.appendRow([
      ex.TextCellValue("Titolo"),
      ex.TextCellValue("Data Scadenza"),
      ex.TextCellValue("Cliente"),
      ex.TextCellValue("Completata"),
      ex.TextCellValue("Note")
    ]);

    for (var doc in docs) {
      var data = doc.data() as Map<String, dynamic>;
      DateTime dt = (data['data'] as Timestamp).toDate();
      sheet.appendRow([
        ex.TextCellValue(data['titolo']?.toString() ?? ""),
        ex.TextCellValue(DateFormat('dd/MM/yyyy HH:mm').format(dt)),
        ex.TextCellValue(data['cliente']?.toString() ?? ""),
        ex.TextCellValue(data['completata'] == true ? "SI" : "NO"),
        ex.TextCellValue(data['note']?.toString() ?? "")
      ]);
    }

    var bytes = excel.save();
    if (bytes != null) {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/Rateizzi_${widget.clienteNome}.xlsx');
      await file.writeAsBytes(bytes);
      await OpenFilex.open(file.path);
    }
  }

  Future<void> _exportPdf(List<QueryDocumentSnapshot> docs) async {
    if (docs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Nessuna rata da esportare.")));
      return;
    }

    final pdf = pw.Document();
    List<List<String>> tableData = [
      ['Titolo', 'Data', 'Cliente', 'Stato', 'Note']
    ];

    for (var doc in docs) {
      var data = doc.data() as Map<String, dynamic>;
      DateTime dt = (data['data'] as Timestamp).toDate();
      tableData.add([
        data['titolo']?.toString() ?? '',
        DateFormat('dd/MM/yyyy HH:mm').format(dt),
        data['cliente']?.toString() ?? '',
        data['completata'] == true ? 'FATTO' : 'PENDENTE',
        data['note']?.toString() ?? ''
      ]);
    }

    pdf.addPage(
      pw.MultiPage(
        build: (context) => [
          pw.Header(
              level: 0,
              child: pw.Text("Studio Amodeo - Rateizzi ${widget.clienteNome}",
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            data: tableData,
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerLeft,
            cellPadding: const pw.EdgeInsets.all(5),
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  }

  @override
  Widget build(BuildContext context) {
    bool isAdmin = FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com";
    bool isAdminProfile = widget.currentProfile == "Studio" || widget.currentProfile == "Roberto";

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.sezioneNome),
        actions: [
          IconButton(
              icon: const Icon(Icons.home),
              onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst)),
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('scadenze')
                .where('id_sezione', isEqualTo: widget.sezioneId)
                .snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const SizedBox();
              return Row(children: [
                IconButton(
                    icon: const Icon(Icons.table_view, color: Colors.green),
                    tooltip: "Esporta Excel",
                    onPressed: () => _exportExcel(snap.data!.docs)),
                IconButton(
                    icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
                    tooltip: "Esporta PDF",
                    onPressed: () => _exportPdf(snap.data!.docs)),
              ]);
            },
          )
        ],
        bottom: TabBar(controller: _tab, tabs: const [
          Tab(text: "ATTIVE"),
          Tab(text: "STORICO"),
          Tab(text: "SCADUTE")
        ]),
      ),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(10),
            child: TextField(
                decoration: const InputDecoration(
                    hintText: "Cerca...", border: OutlineInputBorder()),
                onChanged: (v) => setState(() => search = v.toLowerCase()))),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('scadenze')
                  .where('id_sezione', isEqualTo: widget.sezioneId)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                var list = snap.data!.docs
                    .where((d) => (d['titolo'] ?? "")
                        .toString()
                        .toLowerCase()
                        .contains(search))
                    .toList();
                list.sort((a, b) =>
                    (a['data'] as Timestamp).compareTo(b['data'] as Timestamp));
                DateTime now = DateTime.now();
                var attive = list.where((d) =>
                    !(d['completata'] ?? false) &&
                    (d['data'] as Timestamp).toDate().isAfter(now));
                var storico = list.where((d) => d['completata'] == true).toList();
                var scadute = list.where((d) =>
                    !(d['completata'] ?? false) &&
                    (d['data'] as Timestamp).toDate().isBefore(now));
                return TabBarView(controller: _tab, children: [
                  _buildList(attive.toList()),
                  _buildList(storico),
                  _buildList(scadute.toList())
                ]);
              }),
        )
      ]),
      floatingActionButton: (isAdmin || isAdminProfile)
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton(
                    heroTag: "task",
                    mini: true,
                    onPressed: _nuovoTask,
                    child: const Icon(Icons.add_task)),
                const SizedBox(height: 10),
                FloatingActionButton(
                    heroTag: "rateizzi",
                    onPressed: _nuovoPiano,
                    child: const Icon(Icons.alarm_add)),
              ],
            )
          : null,
    );
  }

  Widget _buildList(List<QueryDocumentSnapshot> docs) {
    return ListView.builder(
        itemCount: docs.length,
        itemBuilder: (context, i) {
          var d = docs[i].data() as Map;
          var dt = (d['data'] as Timestamp).toDate();
          String assegnato = d['assegnatoA'] ?? '';
          return Card(
              child: ListTile(
                  leading: Checkbox(
                      value: d['completata'] ?? false,
                      onChanged: (v) => docs[i].reference.update({'completata': v})),
                  title: Text(d['titolo'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(DateFormat('dd/MM/yy HH:mm').format(dt)),
                      if (assegnato.isNotEmpty)
                        Text("Assegnato: $assegnato",
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                    ],
                  ),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        icon: const Icon(Icons.edit_note),
                        onPressed: () => _edit(docs[i])),
                    IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => docs[i].reference.delete())
                  ])));
        });
  }

  // FIX: Modifica scadenza con DATA + ORA
// Modifica scadenza con DATA + ORA
  void _edit(QueryDocumentSnapshot doc) {
    var d = doc.data() as Map<String, dynamic>;
    final titolo = TextEditingController(text: d['titolo']);
    final note = TextEditingController(text: d['note'] ?? "");
    DateTime date = (d['data'] as Timestamp).toDate();
    TimeOfDay ora = TimeOfDay(hour: date.hour, minute: date.minute);
    String? assegnato = d['assegnatoA'];

    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, s) {
              return AlertDialog(
                title: const Text("Modifica Scadenza"),
                content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: titolo,
                        decoration: const InputDecoration(labelText: "Titolo")),
                    TextField(
                        controller: note,
                        decoration: const InputDecoration(labelText: "Note")),
                    const SizedBox(height: 10),
                    StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
                        builder: (context, snap) {
                          List<DropdownMenuItem<String>> items = [
                            const DropdownMenuItem(value: "", child: Text("Nessuno")),
                            const DropdownMenuItem(value: "Tutti", child: Text("Tutti")),
                            const DropdownMenuItem(value: "Roberto", child: Text("Roberto")),
                          ];
                          if (snap.hasData) {
                            for (var u in snap.data!.docs) {
                              var data = u.data() as Map<String, dynamic>;
                              String n = data['nome'] ?? "Staff";
                              items.add(DropdownMenuItem(value: n, child: Text(n)));
                            }
                          }
                          return DropdownButton<String>(
                            isExpanded: true,
                            value: items.any((i) => i.value == assegnato) ? assegnato : "",
                            hint: const Text("Assegna a..."),
                            items: items,
                            onChanged: (v) => s(() => assegnato = v),
                          );
                        }),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                            onPressed: () async {
                              final sel = await showDatePicker(
                                  context: context,
                                  initialDate: date,
                                  firstDate: DateTime(2023),
                                  lastDate: DateTime(2100));
                              if (sel != null) {
                                s(() => date = DateTime(sel.year, sel.month,
                                    sel.day, ora.hour, ora.minute));
                              }
                            },
                            child: Text("Data: ${DateFormat('dd/MM/yyyy').format(date)}")),
                        TextButton(
                            onPressed: () async {
                              final sel = await showTimePicker(
                                  context: context, initialTime: ora);
                              if (sel != null) {
                                s(() {
                                  ora = sel;
                                  date = DateTime(date.year, date.month,
                                      date.day, sel.hour, sel.minute);
                                });
                              }
                            },
                            child: Text(
                                "Ora: ${ora.hour.toString().padLeft(2, '0')}:${ora.minute.toString().padLeft(2, '0')}")),
                      ],
                    )
                  ]),
                ),
                actions: [
                  ElevatedButton(
                      onPressed: () async {
                        await doc.reference.update({
                          'titolo': titolo.text,
                          'note': note.text,
                          'data': Timestamp.fromDate(date),
                          'assegnatoA': assegnato ?? ''
                        });
                        await NotificationService.syncAllAlarms(
                            profileFilter: widget.currentProfile);
                            if (context.mounted) {
                             Navigator.pop(ctx);
                             }
                      },
                      child: const Text("SALVA"))
                ],
              );
            }));
  }

  // Nuovo Task singolo
  void _nuovoTask() {
    final titolo = TextEditingController();
    final note = TextEditingController();
    DateTime date = DateTime.now().add(const Duration(days: 1));
    TimeOfDay ora = const TimeOfDay(hour: 9, minute: 0);
    String? assegnato = "Tutti";

    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, s) {
              return AlertDialog(
                title: const Text("Nuovo Task"),
                content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: titolo,
                        decoration: const InputDecoration(labelText: "Titolo")),
                    TextField(
                        controller: note,
                        decoration: const InputDecoration(labelText: "Note")),
                    const SizedBox(height: 10),
                    StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
                        builder: (context, snap) {
                          List<DropdownMenuItem<String>> items = [
                            const DropdownMenuItem(value: "", child: Text("Nessuno")),
                            const DropdownMenuItem(value: "Tutti", child: Text("Tutti")),
                            const DropdownMenuItem(value: "Roberto", child: Text("Roberto")),
                          ];
                          if (snap.hasData) {
                            for (var u in snap.data!.docs) {
                              var data = u.data() as Map<String, dynamic>;
                              String n = data['nome'] ?? "Staff";
                              items.add(DropdownMenuItem(value: n, child: Text(n)));
                            }
                          }
                          return DropdownButton<String>(
                            isExpanded: true,
                            value: assegnato,
                            hint: const Text("Assegna a..."),
                            items: items,
                            onChanged: (v) => s(() => assegnato = v),
                          );
                        }),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                            onPressed: () async {
                              final sel = await showDatePicker(
                                  context: context,
                                  initialDate: date,
                                  firstDate: DateTime.now(),
                                  lastDate: DateTime(2100));
                              if (sel != null) s(() => date = sel);
                            },
                            child: Text(DateFormat('dd/MM/yyyy').format(date))),
                        TextButton(
                            onPressed: () async {
                              final sel = await showTimePicker(
                                  context: context, initialTime: ora);
                              if (sel != null) s(() => ora = sel);
                            },
                            child: Text(
                                "${ora.hour.toString().padLeft(2, '0')}:${ora.minute.toString().padLeft(2, '0')}")),
                      ],
                    ),
                  ]),
                ),
                actions: [
                  ElevatedButton(
                      onPressed: () async {
                        DateTime finalDate = DateTime(date.year, date.month,
                            date.day, ora.hour, ora.minute);
                        await FirebaseFirestore.instance.collection('scadenze').add({
                          'titolo': titolo.text,
                          'data': Timestamp.fromDate(finalDate),
                          'id_sezione': widget.sezioneId,
                          'cliente': widget.clienteNome,
                          'completata': false,
                          'note': note.text,
                          'assegnatoA': assegnato ?? ''
                        });
                        await NotificationService.syncAllAlarms(
                            profileFilter: widget.currentProfile);
                        if (context.mounted) {    
                         Navigator.pop(ctx);
                         }
                      },
                      child: const Text("CREA"))
                ],
              );
            }));
  }

  // Piano rateizzi con frequenze e salto weekend
  void _nuovoPiano() async {
    final tCont = TextEditingController();
    final rate = TextEditingController(text: "1");
    final prom = TextEditingController(text: "1, 3");
    DateTime start = DateTime.now();
    TimeOfDay ora = TimeOfDay.now();
    String freq = "Mensile";
    String? assegnato = "Tutti";

    final frequenze = [
      "Mensile",
      "Bimestrale",
      "Trimestrale",
      "Semestrale",
      "Annuale",
    ];

    showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (context, s) {
              return AlertDialog(
                title: const Text("Nuovo Piano Rateizzi"),
                content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: tCont,
                        decoration: const InputDecoration(labelText: "Titolo (oggetto)")),
                    const SizedBox(height: 10),
                    TextField(
                      controller: rate,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: "Numero rate"),
                    ),
                    const SizedBox(height: 10),
                    DropdownButton<String>(
                      isExpanded: true,
                      value: freq,
                      items: frequenze
                          .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                          .toList(),
                      onChanged: (v) => s(() => freq = v ?? "Mensile"),
                    ),
                    const SizedBox(height: 10),
                    StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
                        builder: (context, snap) {
                          List<DropdownMenuItem<String>> items = [
                            const DropdownMenuItem(value: "", child: Text("Nessuno")),
                            const DropdownMenuItem(value: "Tutti", child: Text("Tutti")),
                            const DropdownMenuItem(value: "Roberto", child: Text("Roberto")),
                          ];
                          if (snap.hasData) {
                            for (var u in snap.data!.docs) {
                              var data = u.data() as Map<String, dynamic>;
                              String n = data['nome'] ?? "Staff";
                              items.add(DropdownMenuItem(value: n, child: Text(n)));
                            }
                          }
                          return DropdownButton<String>(
                            isExpanded: true,
                            value: assegnato,
                            hint: const Text("Assegna a..."),
                            items: items,
                            onChanged: (v) => s(() => assegnato = v),
                          );
                        }),
                    const SizedBox(height: 10),
                    TextField(
                      controller: prom,
                      decoration: const InputDecoration(
                          labelText: "Giorni promemoria (es: 1, 3 per 1 e 3 gg prima)"),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () async {
                            final sel = await showDatePicker(
                              context: context,
                              initialDate: start,
                              firstDate: DateTime.now(),
                              lastDate: DateTime(2100),
                            );
                            if (sel != null) s(() => start = sel);
                          },
                          child: Text(DateFormat('dd/MM/yyyy').format(start)),
                        ),
                        TextButton(
                          onPressed: () async {
                            final sel = await showTimePicker(
                              context: context,
                              initialTime: ora,
                            );
                            if (sel != null) s(() => ora = sel);
                          },
                          child: Text(
                              "${ora.hour.toString().padLeft(2, '0')}:${ora.minute.toString().padLeft(2, '0')}"),
                        ),
                      ],
                    ),
                  ]),
                ),
                actions: [
                  ElevatedButton(
                      onPressed: () async {
                        int n = int.tryParse(rate.text) ?? 1;
                        List<int> ggProm = prom.text
                            .split(',')
                            .map((s) => int.tryParse(s.trim()) ?? 0)
                            .toList();

                        int step = switch (freq) {
                          "Mensile" => 1,
                          "Bimestrale" => 2,
                          "Trimestrale" => 3,
                          "Semestrale" => 6,
                          "Annuale" => 12,
                          _ => 1
                        };

                        int created = 0;
                        for (int i = 0; i < n; i++) {
                          var nextDate = DateTime(start.year,
                              start.month + (i * step), start.day, ora.hour, ora.minute);

                          // Anticipa se sabato o domenica
                          while (nextDate.weekday == 6 || nextDate.weekday == 7) {
                            nextDate = nextDate.subtract(const Duration(days: 1));
                          }

                          await FirebaseFirestore.instance.collection('scadenze').add({
                            'titolo': n > 1 ? "${tCont.text} ${i + 1}/$n" : tCont.text,
                            'data': Timestamp.fromDate(nextDate),
                            'id_sezione': widget.sezioneId,
                            'cliente': widget.clienteNome,
                            'completata': false,
                            'note': '',
                            'assegnatoA': assegnato ?? ''
                          });

                          for (int g in ggProm) {
                            DateTime all = nextDate.subtract(Duration(days: g));
                            if (all.isAfter(DateTime.now())) {
                              await NotificationService.scheduleNotification(
                                  all.hashCode,
                                  "Scadenza ${widget.clienteNome}",
                                  tCont.text,
                                  all);
                            }
                          }
                          created++;
                        }

                        await NotificationService.syncAllAlarms(
                            profileFilter: widget.currentProfile);
                        if (context.mounted) {
                           Navigator.pop(ctx);
                           ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text("$created rate create con successo")),
                        );
                        }
                      },
                      child: const Text("CREA"))
                ],
              );
            }));
  }
}

//
// CALENDARIO RIEPILOGO (FILTRATO PER DIPENDENTI)
//
//
// CALENDARIO RIEPILOGO (FILTRATO PER DIPENDENTI)
//
class CalendarioRiepilogo extends StatefulWidget {
  final String currentProfile;
  const CalendarioRiepilogo({super.key, required this.currentProfile});
  @override
  State<CalendarioRiepilogo> createState() => _CalendarioRiepilogoState();
}

class _CalendarioRiepilogoState extends State<CalendarioRiepilogo>
    with SingleTickerProviderStateMixin {
  late TabController _tab;
  String search = "";
  
  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
  }

  @override
  Widget build(BuildContext context) {
    bool isAdminProfile =
        widget.currentProfile == "Studio" || widget.currentProfile == "Roberto";

    return Scaffold(
      appBar: PreferredSize(
          preferredSize: const Size.fromHeight(120),
          child: Column(children: [
            Padding(
                padding: const EdgeInsets.all(10),
                child: TextField(
                    decoration: const InputDecoration(
                        hintText: "Cerca...",
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.search)),
                    onChanged: (v) => setState(() => search = v.toLowerCase()))),
            TabBar(
                controller: _tab,
                labelColor: Colors.blue,
                unselectedLabelColor: Colors.grey,
                tabs: const [
                  Tab(text: "ATTIVE"),
                  Tab(text: "STORICO"),
                  Tab(text: "SCADUTE")
                ])
          ])),
      body: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('sezioni').snapshots(),
          builder: (context, sezSnap) {
            if (!sezSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            var sezioniVisibili = sezSnap.data!.docs.where((s) {
              var d = s.data() as Map;
              if (isAdminProfile) return true;
              String ass = d['assegnatoA'] ?? "Tutti";
              return ass == widget.currentProfile || ass == "Tutti";
            }).map((s) => s.id).toSet();

            return StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance.collection('scadenze').snapshots(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  DateTime now = DateTime.now();
                  var docs = snap.data!.docs.where((d) {
                    var data = d.data() as Map<String, dynamic>;
                    var t = (data['titolo'] ?? '').toString().toLowerCase();
                    var c = (data['cliente'] ?? '').toString().toLowerCase();
                    String idSezione = data['id_sezione'] ?? '';

                    if (!sezioniVisibili.contains(idSezione)) return false;

                    if (!isAdminProfile) {
                      String assTask = data['assegnatoA'] ?? '';
                      if (assTask.isNotEmpty &&
                          assTask != 'Tutti' &&
                          assTask != widget.currentProfile) {
                        return false;
                      }
                    }

                    return t.contains(search) || c.contains(search);
                  }).toList();

                  var att = docs.where((d) {
                    var data = d.data() as Map;
                    return !(data['completata'] ?? false) &&
                        (data['data'] as Timestamp).toDate().isAfter(now);
                  });
                  var sto = docs.where((d) {
                    var data = d.data() as Map;
                    return data['completata'] == true;
                  });
                  var sca = docs.where((d) {
                    var data = d.data() as Map;
                    return !(data['completata'] ?? false) &&
                        (data['data'] as Timestamp).toDate().isBefore(now);
                  });

                  return TabBarView(controller: _tab, children: [
                    _list(att.toList(), Colors.blue),
                    _list(sto.toList(), Colors.green),
                    _list(sca.toList(), Colors.red),
                  ]);
                });
          }),
    );
  }

  Widget _list(List<QueryDocumentSnapshot> docs, Color col) {
    docs.sort((a, b) => (a['data'] as Timestamp).compareTo(b['data'] as Timestamp));
    return ListView.builder(
        itemCount: docs.length,
        itemBuilder: (context, i) {
          var d = docs[i];
          var data = d.data() as Map;
          DateTime dt = (data['data'] as Timestamp).toDate();
          return ListTile(
              leading: Checkbox(
                  value: data['completata'] ?? false,
                  onChanged: (v) => d.reference.update({'completata': v})),
              title: Text(data['titolo'] ?? "",
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                  "${data['cliente']} - ${DateFormat('dd/MM/yy HH:mm').format(dt)}"),
              trailing: Icon(Icons.circle, color: col, size: 10));
        });
  }
}

//
// GESTIONE ADMIN (Staff + Clienti)
//
class GestioneAdminPage extends StatelessWidget {
  const GestioneAdminPage({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: const TabBar(tabs: [
            Tab(icon: Icon(Icons.people), text: "Staff"),
            Tab(icon: Icon(Icons.contact_page), text: "Clienti")
          ]),
          body: const TabBarView(children: [
            GestioneStaffSubPage(),
            AnagraficaClientiSubPage(),
          ]),
        ));
  }
}

class GestioneStaffSubPage extends StatelessWidget {
  const GestioneStaffSubPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('utenti').snapshots(),
          builder: (context, snap) {
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            var docs = snap.data!.docs;
            return ListView(
                children: docs.map((u) {
              var data = u.data() as Map<String, dynamic>;
              String nome = data['nome'] ?? "N/A";
              return ListTile(
                  leading: const Icon(Icons.person),
                  title: Text(nome),
                  subtitle: Text(u.id),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        icon: const Icon(Icons.edit, color: Colors.blue),
                        onPressed: () {
                          final c = TextEditingController(text: nome);
                          showDialog(
                              context: context,
                              builder: (_) => AlertDialog(
                                      title: const Text("Modifica Nome Staff"),
                                      content: TextField(controller: c),
                                      actions: [
                                        ElevatedButton(
                                            onPressed: () {
                                              u.reference.update({'nome': c.text.trim()});
                                              Navigator.pop(context);
                                            },
                                            child: const Text("SALVA"))
                                      ]));
                        }),
                    IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => u.reference.delete())
                  ]));
            }).toList());
          }),
      floatingActionButton: FloatingActionButton(
          onPressed: () {
            final n = TextEditingController();
            final e = TextEditingController();
            showDialog(
                context: context,
                builder: (_) => AlertDialog(
                        title: const Text("Nuovo Staff"),
                        content: Column(mainAxisSize: MainAxisSize.min, children: [
                          TextField(
                              controller: n,
                              decoration: const InputDecoration(labelText: "Nome")),
                          TextField(
                              controller: e,
                              decoration: const InputDecoration(labelText: "Email"))
                        ]),
                        actions: [
                          ElevatedButton(
                              onPressed: () {
                                if (n.text.isNotEmpty && e.text.isNotEmpty) {
                                  FirebaseFirestore.instance
                                      .collection('utenti')
                                      .doc(e.text.trim())
                                      .set({'nome': n.text.trim()});
                                }
                                Navigator.pop(context);
                              },
                              child: const Text("CREA"))
                        ]));
          },
          child: const Icon(Icons.person_add)),
    );
  }
}

class AnagraficaClientiSubPage extends StatelessWidget {
  const AnagraficaClientiSubPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
        body: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('clienti').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              var docs = snap.data!.docs;
              return ListView(
                  children: docs.map((d) {
                var c = d.data() as Map<String, dynamic>;
                return Card(
                    child: ListTile(
                  title: Text(c['nome'] ?? "",
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text("CF: ${c['cf'] ?? '-'} | P.IVA: ${c['piva'] ?? '-'}"),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        icon: const Icon(Icons.edit, color: Colors.blue),
                        onPressed: () => _editCliente(context, d)),
                    IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => d.reference.delete())
                  ]),
                ));
              }).toList());
            }),
        floatingActionButton: FloatingActionButton(
            onPressed: () => _editCliente(context, null),
            child: const Icon(Icons.add_business)));
  }

  void _editCliente(BuildContext context, DocumentSnapshot? doc) {
    final data = doc?.data() as Map<String, dynamic>?;
    final nome = TextEditingController(text: data?['nome'] ?? "");
    final piva = TextEditingController(text: data?['piva'] ?? "");
    final cf = TextEditingController(text: data?['cf'] ?? "");
    final sede = TextEditingController(text: data?['sede'] ?? "");
    final pec = TextEditingController(text: data?['pec'] ?? "");

    showDialog(
        context: context,
        builder: (_) => AlertDialog(
              title: Text(doc == null ? "Nuovo Cliente" : "Modifica Cliente"),
              content: SingleChildScrollView(
                  child: Column(children: [
                TextField(
                    controller: nome,
                    decoration: const InputDecoration(labelText: "Ragione Sociale")),
                TextField(
                    controller: piva,
                    decoration: const InputDecoration(labelText: "Partita IVA")),
                TextField(
                    controller: cf,
                    decoration: const InputDecoration(labelText: "Codice Fiscale")),
                TextField(
                    controller: sede,
                    decoration: const InputDecoration(labelText: "Sede")),
                TextField(
                    controller: pec,
                    decoration: const InputDecoration(labelText: "PEC/Email")),
              ])),
              actions: [
                ElevatedButton(
                    onPressed: () {
                      var payload = {
                        'nome': nome.text,
                        'piva': piva.text,
                        'cf': cf.text,
                        'sede': sede.text,
                        'pec': pec.text
                      };
                      if (doc == null) {
                        FirebaseFirestore.instance.collection('clienti').add(payload);
                      } else {
                        doc.reference.update(payload);
                      }
                      Navigator.pop(context);
                    },
                    child: const Text("SALVA"))
              ],
            ));
  }
}