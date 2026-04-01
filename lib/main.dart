//import 'dart:io' show Platform;
//import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'firebase_options.dart';
import 'package:flutter/foundation.dart' show kIsWeb; // Aggiunto
import 'package:firebase_messaging/firebase_messaging.dart'; 
// --- SERVIZIO NOTIFICHE E ALLARMI ---
class NotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

  static Future<void> init() async {
    tz.initializeTimeZones();
    // Imposta il fuso orario solo se non siamo sul Web
    if (!kIsWeb) {
      try {
        tz.setLocalLocation(tz.getLocation('Europe/Rome'));
      } catch (e) {
        debugPrint("Errore fuso orario: $e");
      }
    }

    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    await _notificationsPlugin.initialize(const InitializationSettings(
      android: androidSettings, 
      iOS: darwinSettings,
      macOS: darwinSettings,
    ));
  }

  // NUOVO: Permessi per iPhone/Mac quando usi il link Web
  static Future<void> requestWebPermissions() async {
    if (!kIsWeb) return;
    try {
      FirebaseMessaging messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      String? token = await messaging.getToken();
      debugPrint("Token Web: $token");
    } catch (e) {
      debugPrint("Errore permessi web: $e");
    }
  }

  static Future<void> scheduleNotification(int id, String titolo, String corpo, DateTime data) async {
    if (kIsWeb) return; // Le notifiche locali programmate non vanno su Web
    try {
      await _notificationsPlugin.zonedSchedule(
        id, titolo, corpo,
        tz.TZDateTime.from(data, tz.local),
        const NotificationDetails(
          android: AndroidNotificationDetails('studio_amodeo', 'Allarmi', importance: Importance.max),
          iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true),
          macOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true),
        ),
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint("Errore schedule: $e");
    }
  }

  static Future<void> syncAllAlarms() async {
    if (kIsWeb) return;
    try {
      await _notificationsPlugin.cancelAll();
      final now = DateTime.now();
      final snap = await FirebaseFirestore.instance
          .collection('scadenze')
          .where('completata', isEqualTo: false)
          .get();

      for (var doc in snap.docs) {
        final data = doc.data();
        if (data.containsKey('data')) {
          final DateTime date = (data['data'] as Timestamp).toDate();
          if (date.isAfter(now)) {
            await scheduleNotification(
              doc.id.hashCode, 
              "Scadenza Studio", 
              "${data['titolo'] ?? 'Scadenza'} - ${data['cliente'] ?? 'Cliente'}", 
              date
            );
          }
        }
      }
    } catch (e) {
      debugPrint("Errore Sync: $e");
    }
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  await NotificationService.init();

  // Se l'app è aperta dal link (Web), chiede il permesso per i messaggi
  if (kIsWeb) {
    await NotificationService.requestWebPermissions();
  }

  runApp(const StudioAmodeoApp());
}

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
        email: _email.text.trim(), 
        password: _pass.text.trim()
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Errore: $e")));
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
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.account_balance, size: 80, color: Colors.blue),
              const SizedBox(height: 20),
              TextField(controller: _email, decoration: const InputDecoration(labelText: "Email Studio", border: OutlineInputBorder())),
              const SizedBox(height: 15),
              TextField(controller: _pass, decoration: const InputDecoration(labelText: "Password", border: OutlineInputBorder()), obscureText: true),
              const SizedBox(height: 20),
              _loading ? const CircularProgressIndicator() : ElevatedButton(onPressed: _login, child: const Text("ACCEDI STUDIO"))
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
  
  bool get isAdmin => FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com";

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
        var doc = await FirebaseFirestore.instance.collection('utenti').doc(user.email).get();
        if (doc.exists) {
          var data = doc.data() as Map<String, dynamic>;
          setState(() => currentProfile = data.containsKey('nome') ? data['nome'] : "Dipendente");
        }
      }
    }
    setState(() => _initialized = true);
    NotificationService.syncAllAlarms();
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final List<Widget> pages = [
      ClientiPage(currentProfile: currentProfile),
      CalendarioRiepilogo(currentProfile: currentProfile),
      if (isAdmin) const GestioneAdminPage() else const SizedBox(),
      const SezioneImpostazioni(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text("Profilo: $currentProfile"),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync), 
            onPressed: () async {
              await NotificationService.syncAllAlarms();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Allarmi Sincronizzati!")));
            }
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: () => FirebaseAuth.instance.signOut()),
        ],
      ),
      body: Column(
        children: [
          if (isAdmin && _currentIndex == 0) Container(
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
                  String nA = dataA.containsKey('nome') ? dataA['nome'].toString().toLowerCase() : "";
                  String nB = dataB.containsKey('nome') ? dataB['nome'].toString().toLowerCase() : "";
                  return nA.compareTo(nB);
                });
                return ListView(
                  scrollDirection: Axis.horizontal, 
                  children: [
                    _buildAvatar("Studio", "Studio"),
                    ...docs.map((u) {
                      var data = u.data() as Map<String, dynamic>;
                      String nome = data.containsKey('nome') ? data['nome'] : "Staff";
                      return _buildAvatar(nome, nome);
                    })
                  ]
                );
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(child: pages[_currentIndex]),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _currentIndex, 
        onTap: (index) {
          setState(() => _currentIndex = index);
        },
        items: [
          const BottomNavigationBarItem(icon: Icon(Icons.folder_shared), label: "Cartelle"),
          const BottomNavigationBarItem(icon: Icon(Icons.calendar_month), label: "Scadenze"),
          if (isAdmin) const BottomNavigationBarItem(icon: Icon(Icons.admin_panel_settings), label: "Gestione"),
          const BottomNavigationBarItem(icon: Icon(Icons.tune), label: "Impostazioni"),
        ],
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
              child: Text(label.isNotEmpty ? label[0].toUpperCase() : "?", style: TextStyle(color: isMe ? Colors.white : Colors.black))
            ),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: isMe ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}

class SezioneImpostazioni extends StatelessWidget {
  const SezioneImpostazioni({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.settings_suggest, size: 100, color: Colors.blueGrey),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade50),
            onPressed: () => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout, color: Colors.red),
            label: const Text("RESET / LOGOUT", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}

// --- PAGINA GESTIONE ADMIN (STAFF + ANAGRAFICA) ---
class GestioneAdminPage extends StatelessWidget {
  const GestioneAdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: const TabBar(
          tabs: [
            Tab(icon: Icon(Icons.people), text: "Staff"),
            Tab(icon: Icon(Icons.contact_page), text: "Anagrafica Clienti"),
          ],
        ),
        body: const TabBarView(
          children: [
            GestioneStaffSubPage(),
            AnagraficaClientiSubPage(),
          ],
        ),
      ),
    );
  }
}

// --- CLIENTI (HOME - SOLO VISUALIZZAZIONE) ---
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
    bool isAdminProfile = widget.currentProfile == "Studio";

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10), 
            child: TextField(
              decoration: const InputDecoration(hintText: "Cerca Cartella Cliente...", prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), 
              onChanged: (v) => setState(() => search = v.toLowerCase())
            )
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('sezioni').snapshots(),
              builder: (context, sezSnap) {
                if (!sezSnap.hasData) return const Center(child: CircularProgressIndicator());
                var vIds = sezSnap.data!.docs.where((s) {
                  var d = s.data() as Map;
                  return isAdminProfile || (d['assegnatoA'] ?? "Tutti") == widget.currentProfile || d['assegnatoA'] == "Tutti";
                }).map((s) => s['cliente_id']?.toString() ?? "").toSet();

                return StreamBuilder<QuerySnapshot>(
                  stream: FirebaseFirestore.instance.collection('clienti').snapshots(),
                  builder: (context, snap) {
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                    var docs = snap.data!.docs.where((c) {
                      var data = c.data() as Map<String, dynamic>;
                      String nome = (data['nome'] ?? "").toString().toLowerCase();
                      return (isAdminProfile || vIds.contains(c.id)) && nome.contains(search);
                    }).toList();
                    docs.sort((a, b) {
                      var dataA = a.data() as Map<String, dynamic>;
                      var dataB = b.data() as Map<String, dynamic>;
                      return (dataA['nome'] ?? "").toString().toLowerCase().compareTo((dataB['nome'] ?? "").toString().toLowerCase());
                    });
                    return GridView.builder(
                      padding: const EdgeInsets.all(10),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 1.2, crossAxisSpacing: 10, mainAxisSpacing: 10),
                      itemCount: docs.length, 
                      itemBuilder: (context, i) {
                        var data = docs[i].data() as Map<String, dynamic>;
                        var nomeC = data['nome'] ?? 'Senza Nome';
                        return GestureDetector(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (ctx) => CartellePage(clienteId: docs[i].id, clienteNome: nomeC, currentProfile: widget.currentProfile))),
                          child: Card(
                            elevation: 4,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.folder, size: 50, color: Colors.orangeAccent),
                                const SizedBox(height: 10),
                                Text(nomeC, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        );
                      }
                    );
                  },
                );
              },
            )
          ),
        ],
      ),
    );
  }
}

// --- SUB-PAGE ANAGRAFICA CLIENTI (DENTRO GESTIONE) ---
class AnagraficaClientiSubPage extends StatelessWidget {
  const AnagraficaClientiSubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('clienti').snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          var docs = snap.data!.docs.toList();
          return ListView.builder(
            itemCount: docs.length,
            itemBuilder: (context, i) {
              var data = docs[i].data() as Map<String, dynamic>;
              return Card(
                child: ListTile(
                  title: Text(data['nome'] ?? "N/A", style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text("P.IVA: ${data['piva'] ?? '-'} | CF: ${data['cf'] ?? '-'}"),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(icon: const Icon(Icons.edit, color: Colors.blue), onPressed: () => _dialogNuovoCliente(context, doc: docs[i])),
                      IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => docs[i].reference.delete()),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _dialogNuovoCliente(context),
        child: const Icon(Icons.add_business),
      ),
    );
  }

  void _dialogNuovoCliente(BuildContext context, {DocumentSnapshot? doc}) {
    final data = doc?.data() as Map<String, dynamic>?;
    final nome = TextEditingController(text: data?['nome'] ?? "");
    final piva = TextEditingController(text: data?['piva'] ?? "");
    final cf = TextEditingController(text: data?['cf'] ?? "");
    final sede = TextEditingController(text: data?['sede'] ?? "");
    final pec = TextEditingController(text: data?['pec'] ?? "");

    showDialog(context: context, builder: (ctx) => AlertDialog(
      title: Text(doc == null ? "Nuova Anagrafica Cliente" : "Modifica Anagrafica"),
      content: SingleChildScrollView(
        child: Column(
          children: [
            TextField(controller: nome, decoration: const InputDecoration(labelText: "Ragione Sociale")),
            TextField(controller: piva, decoration: const InputDecoration(labelText: "Partita IVA")),
            TextField(controller: cf, decoration: const InputDecoration(labelText: "Codice Fiscale")),
            TextField(controller: sede, decoration: const InputDecoration(labelText: "Sede Legale")),
            TextField(controller: pec, decoration: const InputDecoration(labelText: "PEC/Email")),
          ],
        ),
      ),
      actions: [
        ElevatedButton(onPressed: () {
          final payload = {
            'nome': nome.text.trim(),
            'piva': piva.text.trim(),
            'cf': cf.text.trim(),
            'sede': sede.text.trim(),
            'pec': pec.text.trim(),
          };
          if (doc == null) {
            FirebaseFirestore.instance.collection('clienti').add(payload);
          } else {
            doc.reference.update(payload);
          }
          Navigator.pop(ctx);
        }, child: const Text("SALVA CLIENTE"))
      ],
    ));
  }
}

// --- SUB-PAGE STAFF (DENTRO GESTIONE) ---
class GestioneStaffSubPage extends StatelessWidget {
  const GestioneStaffSubPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('utenti').snapshots(), 
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          var docs = snap.data!.docs.toList();
          return ListView(
            children: docs.map((u) {
              var data = u.data() as Map<String, dynamic>;
              String nStaff = data['nome']?.toString() ?? "Senza Nome";
              return ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person)), 
                title: Text(nStaff), 
                subtitle: Text(u.id), 
                trailing: Row(
                  mainAxisSize: MainAxisSize.min, 
                  children: [
                    IconButton(icon: const Icon(Icons.edit, color: Colors.blue), onPressed: () {
                        final c = TextEditingController(text: nStaff);
                        showDialog(context: context, builder: (ctx) => AlertDialog(
                          title: const Text("Modifica Staff"), 
                          content: TextField(controller: c), 
                          actions: [
                            ElevatedButton(onPressed: () {
                              u.reference.update({'nome': c.text});
                              Navigator.pop(ctx);
                            }, child: const Text("SALVA"))
                          ]
                        ));
                    }),
                    IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => u.reference.delete()),
                  ]
                ),
              );
            }).toList()
          );
        }
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          final n = TextEditingController();
          final e = TextEditingController();
          showDialog(context: context, builder: (ctx) => AlertDialog(
            title: const Text("Nuovo Staff"), 
            content: Column(
              mainAxisSize: MainAxisSize.min, 
              children: [
                TextField(controller: n, decoration: const InputDecoration(labelText: "Nome")), 
                TextField(controller: e, decoration: const InputDecoration(labelText: "Email"))
              ]
            ), 
            actions: [
              ElevatedButton(onPressed: () {
                if (n.text.isNotEmpty && e.text.isNotEmpty) {
                  FirebaseFirestore.instance.collection('utenti').doc(e.text.trim()).set({'nome': n.text.trim()});
                }
                Navigator.pop(ctx);
              }, child: const Text("CREA"))
            ]
          ));
        }, 
        child: const Icon(Icons.person_add)
      ),
    );
  }
}

// --- CARTELLE ---
class CartellePage extends StatefulWidget {
  final String clienteId, clienteNome, currentProfile;
  const CartellePage({super.key, required this.clienteId, required this.clienteNome, required this.currentProfile});

  @override
  State<CartellePage> createState() => _CartellePageState();
}

class _CartellePageState extends State<CartellePage> {
  String search = "";

  @override
  Widget build(BuildContext context) {
    bool isAdminReal = FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com";
    bool isAdminProfile = widget.currentProfile == "Studio";

    return Scaffold(
      appBar: AppBar(title: Text(widget.clienteNome)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10), 
            child: TextField(
              decoration: const InputDecoration(hintText: "Cerca Cartella...", prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), 
              onChanged: (v) => setState(() => search = v.toLowerCase())
            )
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('sezioni').where('cliente_id', isEqualTo: widget.clienteId).snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                var docs = snap.data!.docs.where((d) {
                  var data = d.data() as Map<String, dynamic>;
                  var ass = data['assegnatoA'] ?? "Tutti";
                  String nome = (data['nome'] ?? "").toString().toLowerCase();
                  return (isAdminProfile || ass == widget.currentProfile || ass == "Tutti") && nome.contains(search);
                }).toList();
                docs.sort((a, b) {
                  var dataA = a.data() as Map<String, dynamic>;
                  var dataB = b.data() as Map<String, dynamic>;
                  return (dataA['nome'] ?? "").toString().toLowerCase().compareTo((dataB['nome'] ?? "").toString().toLowerCase());
                });
                return ListView.builder(
                  itemCount: docs.length, 
                  itemBuilder: (context, i) {
                    var d = docs[i].data() as Map<String, dynamic>;
                    bool nOn = d['notifiche'] ?? true;
                    return Card(
                      child: ListTile(
                        leading: Icon(nOn ? Icons.notifications_active : Icons.notifications_off, color: nOn ? Colors.green : Colors.grey), 
                        title: Text(d['nome'] ?? 'Senza Nome'), 
                        subtitle: Text("Assegnata: ${d['assegnatoA'] ?? 'Tutti'}"), 
                        trailing: isAdminReal ? IconButton(icon: const Icon(Icons.edit), onPressed: () => _dialogModifica(context, docs[i])) : null, 
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (ctx) => TasksPage(sezioneId: docs[i].id, sezioneNome: d['nome'] ?? "", clienteNome: widget.clienteNome))),
                      )
                    );
                  }
                );
              },
            )
          ),
        ],
      ),
      floatingActionButton: isAdminReal ? FloatingActionButton(onPressed: () => _dialogNuova(context), child: const Icon(Icons.create_new_folder)) : null,
    );
  }

  void _dialogNuova(BuildContext context) {
    final c = TextEditingController();
    String? staff;
    bool nOn = true;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setDS) => AlertDialog(
      title: const Text("Nuova Cartella"), 
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min, 
          children: [
            TextField(controller: c, decoration: const InputDecoration(labelText: "Nome")),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('utenti').snapshots(), 
              builder: (context, snap) {
                if (!snap.hasData) return const SizedBox();
                var docs = snap.data!.docs.toList();
                return DropdownButton<String>(
                  isExpanded: true, 
                  value: staff, 
                  hint: const Text("Assegna a..."), 
                  items: docs.map((u) {
                    var data = u.data() as Map<String, dynamic>;
                    String n = data['nome'] ?? "Staff";
                    return DropdownMenuItem(value: n, child: Text(n));
                  }).toList(), 
                  onChanged: (v) => setDS(() => staff = v)
                );
              }
            ),
            SwitchListTile(title: const Text("Notifiche"), value: nOn, onChanged: (v) => setDS(() => nOn = v)),
          ],
        ),
      ), 
      actions: [
        ElevatedButton(onPressed: () {
          FirebaseFirestore.instance.collection('sezioni').add({
            'nome': c.text, 
            'cliente_id': widget.clienteId, 
            'cliente_nome': widget.clienteNome, 
            'assegnatoA': staff ?? "Tutti", 
            'notifiche': nOn
          });
          Navigator.pop(ctx);
        }, child: const Text("CREA"))
      ]
    )));
  }

  void _dialogModifica(BuildContext context, QueryDocumentSnapshot doc) {
    var data = doc.data() as Map<String, dynamic>;
    final c = TextEditingController(text: data['nome'] ?? "");
    String? staff = data['assegnatoA'] ?? "Tutti";
    bool nOn = data['notifiche'] ?? true;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setDS) => AlertDialog(
      title: const Text("Modifica Cartella"), 
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min, 
          children: [
            TextField(controller: c, decoration: const InputDecoration(labelText: "Nome")),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('utenti').snapshots(), 
              builder: (context, snap) {
                if (!snap.hasData) return const SizedBox();
                var docs = snap.data!.docs.toList();
                return DropdownButton<String>(
                  isExpanded: true, 
                  value: staff, 
                  items: docs.map((u) {
                    var d = u.data() as Map<String, dynamic>;
                    String n = d['nome'] ?? "Staff";
                    return DropdownMenuItem(value: n, child: Text(n));
                  }).toList(), 
                  onChanged: (v) => setDS(() => staff = v)
                );
              }
            ),
            SwitchListTile(title: const Text("Notifiche"), value: nOn, onChanged: (v) => setDS(() => nOn = v)),
          ],
        ),
      ), 
      actions: [
        TextButton(
          onPressed: () async {
            var rate = await FirebaseFirestore.instance.collection('scadenze').where('id_sezione', isEqualTo: doc.id).get();
            for(var r in rate.docs) { await r.reference.delete(); }
            await doc.reference.delete();
            if(!context.mounted) return;
            Navigator.pop(ctx);
          }, 
          child: const Text("ELIMINA", style: TextStyle(color: Colors.red))
        ),
        ElevatedButton(onPressed: () {
          doc.reference.update({'nome': c.text, 'assegnatoA': staff, 'notifiche': nOn});
          Navigator.pop(ctx);
        }, child: const Text("SALVA"))
      ]
    )));
  }
}

// --- TASKS ---
class TasksPage extends StatefulWidget {
  final String sezioneId, sezioneNome, clienteNome;
  const TasksPage({super.key, required this.sezioneId, required this.sezioneNome, required this.clienteNome});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String search = "";

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  Widget build(BuildContext context) {
    bool isAdminReal = FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com";
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.sezioneNome), 
        bottom: TabBar(controller: _tabController, tabs: const [Tab(text: "ATTIVE"), Tab(text: "STORICO"), Tab(text: "SCADUTE")])
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10), 
            child: TextField(
              decoration: const InputDecoration(hintText: "Cerca Scadenza...", prefixIcon: Icon(Icons.search), border: OutlineInputBorder()), 
              onChanged: (v) => setState(() => search = v.toLowerCase())
            )
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('scadenze').where('id_sezione', isEqualTo: widget.sezioneId).snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                var docs = snap.data!.docs.where((d) => (d['titolo'] ?? "").toString().toLowerCase().contains(search)).toList();
                docs.sort((a, b) => (a['data'] as Timestamp).compareTo(b['data'] as Timestamp));
                DateTime ora = DateTime.now();
                var attive = docs.where((d) => !(d['completata'] ?? false) && (d['data'] as Timestamp).toDate().isAfter(ora)).toList();
                var storico = docs.where((d) => (d['completata'] ?? false)).toList();
                var scadute = docs.where((d) => !(d['completata'] ?? false) && (d['data'] as Timestamp).toDate().isBefore(ora)).toList();
                return TabBarView(controller: _tabController, children: [_buildList(attive), _buildList(storico), _buildList(scadute)]);
              },
            )
          ),
        ],
      ),
      floatingActionButton: isAdminReal ? FloatingActionButton(onPressed: _nuovoPiano, child: const Icon(Icons.alarm_add)) : null,
    );
  }

  Widget _buildList(List<QueryDocumentSnapshot> docs) {
    return ListView.builder(
      itemCount: docs.length, 
      itemBuilder: (context, i) {
        var d = docs[i];
        var data = d.data() as Map;
        DateTime dt = (data['data'] as Timestamp).toDate();
        return Card(
          child: ListTile(
            leading: Checkbox(value: data['completata'] ?? false, onChanged: (v) => d.reference.update({'completata': v})), 
            title: Text(data['titolo'] ?? 'Senza Titolo', style: const TextStyle(fontWeight: FontWeight.bold)), 
            subtitle: Text("Scadenza: ${DateFormat('dd/MM/yy - HH:mm').format(dt)}\nNote: ${data['note'] ?? ''}"), 
            trailing: Row(
              mainAxisSize: MainAxisSize.min, 
              children: [
                IconButton(icon: const Icon(Icons.edit_note), onPressed: () => _editTaskDialog(d)),
                if (FirebaseAuth.instance.currentUser?.email == "ro.amodeo@gmail.com") 
                  IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => d.reference.delete()),
              ]
            ),
          )
        );
      }
    );
  }

  void _editTaskDialog(QueryDocumentSnapshot doc) {
    var data = doc.data() as Map;
    final n = TextEditingController(text: data['note'] ?? "");
    final t = TextEditingController(text: data['titolo'] ?? "");
    DateTime currentDt = (data['data'] as Timestamp).toDate();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setDS) => AlertDialog(
      title: const Text("Modifica Scadenza"), 
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min, 
          children: [
            TextField(controller: t, decoration: const InputDecoration(labelText: "Titolo")),
            TextField(controller: n, decoration: const InputDecoration(labelText: "Note")),
            TextButton(onPressed: () async {
              DateTime? d = await showDatePicker(context: context, initialDate: currentDt, firstDate: DateTime(2000), lastDate: DateTime(2100));
              if (d != null) {
                if (!context.mounted) return;
                TimeOfDay? time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(currentDt));
                if (time != null) setDS(() => currentDt = DateTime(d.year, d.month, d.day, time.hour, time.minute));
              }
            }, child: Text("Data: ${DateFormat('dd/MM/yy HH:mm').format(currentDt)}")),
          ],
        ),
      ), 
      actions: [
        ElevatedButton(onPressed: () async {
          await doc.reference.update({'note': n.text, 'titolo': t.text, 'data': Timestamp.fromDate(currentDt)});
          await NotificationService.syncAllAlarms();
          if (!context.mounted) return;
          Navigator.pop(ctx);
        }, child: const Text("SALVA"))
      ],
    )));
  }

  void _nuovoPiano() async {
    final tCont = TextEditingController();
    final rateCont = TextEditingController(text: "1");
    final promCont = TextEditingController(text: "1, 3");
    DateTime dIniz = DateTime.now();
    TimeOfDay oIniz = TimeOfDay.now();
    String freq = "Mensile";
    var sezDoc = await FirebaseFirestore.instance.collection('sezioni').doc(widget.sezioneId).get();
    bool notifOn = sezDoc.data()?['notifiche'] ?? true;
    if (!mounted) return;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (context, setDS) => AlertDialog(
      title: const Text("Nuovo Piano"), 
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min, 
          children: [
            TextField(controller: tCont, decoration: const InputDecoration(labelText: "Oggetto")),
            TextField(controller: rateCont, decoration: const InputDecoration(labelText: "Rate"), keyboardType: TextInputType.number),
            DropdownButton<String>(
              value: freq, 
              isExpanded: true, 
              items: ["Mensile", "Bimestrale", "Trimestrale", "Semestrale", "Annuale"].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), 
              onChanged: (v) => setDS(() => freq = v!)
            ),
            TextField(controller: promCont, decoration: const InputDecoration(labelText: "Giorni promemoria (es: 1, 3)")),
            Row(
              children: [
                TextButton(onPressed: () async {
                  DateTime? d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime.now(), lastDate: DateTime(2040));
                  if (d != null) setDS(() => dIniz = d);
                }, child: Text(DateFormat('dd/MM/yy').format(dIniz))),
                TextButton(onPressed: () async {
                  if (!context.mounted) return;
                  TimeOfDay? t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
                  if (t != null) setDS(() => oIniz = t);
                }, child: Text(oIniz.format(context))),
              ],
            ),
          ]
        )
      ), 
      actions: [
        ElevatedButton(onPressed: () async {
          int n = int.tryParse(rateCont.text) ?? 1;
          List<int> ggP = promCont.text.split(',').map((s) => int.tryParse(s.trim()) ?? 0).toList();
          int step = freq=="Mensile"?1 : freq=="Bimestrale"?2 : freq=="Trimestrale"?3 : freq=="Semestrale"?6 : 12;
          for (int i = 0; i < n; i++) {
            DateTime base = DateTime(dIniz.year, dIniz.month + (i * step), dIniz.day, oIniz.hour, oIniz.minute);
            if (base.weekday == 6) base = base.subtract(const Duration(days: 1));
            if (base.weekday == 7) base = base.subtract(const Duration(days: 2));
            await FirebaseFirestore.instance.collection('scadenze').add({
              'titolo': n > 1 ? "${tCont.text} ${i+1}/$n" : tCont.text, 
              'data': Timestamp.fromDate(base), 
              'id_sezione': widget.sezioneId, 
              'cliente': widget.clienteNome, 
              'completata': false, 
              'note': ''
            });
            if (notifOn) {
              for (var g in ggP) {
                DateTime all = base.subtract(Duration(days: g));
                if (all.isAfter(DateTime.now())) {
                  NotificationService.scheduleNotification(base.millisecondsSinceEpoch ~/ 1000 + g, "Studio Amodeo", "${tCont.text} - ${widget.clienteNome}", all);
                }
              }
            }
          }
          await NotificationService.syncAllAlarms();
          if (!context.mounted) return;
          Navigator.pop(ctx);
        }, child: const Text("GENERA"))
      ]
    )));
  }
}

// --- CALENDARIO RIEPILOGO ---
class CalendarioRiepilogo extends StatefulWidget {
  final String currentProfile;
  const CalendarioRiepilogo({super.key, required this.currentProfile});

  @override
  State<CalendarioRiepilogo> createState() => _CalendarioRiepilogoState();
}

class _CalendarioRiepilogoState extends State<CalendarioRiepilogo> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String search = "";

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  Widget build(BuildContext context) {
    bool isAdminProfile = widget.currentProfile == "Studio";
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(110),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10), 
              child: TextField(
                decoration: const InputDecoration(hintText: "Cerca nel Calendario...", prefixIcon: Icon(Icons.search), border: OutlineInputBorder(), isDense: true), 
                onChanged: (v) => setState(() => search = v.toLowerCase())
              )
            ),
            TabBar(
              controller: _tabController,
              labelColor: Colors.blue,
              unselectedLabelColor: Colors.grey,
              tabs: const [Tab(text: "ATTIVE"), Tab(text: "STORICO"), Tab(text: "SCADUTE")]
            )
          ],
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('sezioni').snapshots(),
        builder: (context, sezSnap) {
          if (!sezSnap.hasData) return const Center(child: CircularProgressIndicator());
          var vIds = sezSnap.data!.docs.where((s) {
            var d = s.data() as Map;
            return isAdminProfile || (d['assegnatoA'] ?? "Tutti") == widget.currentProfile || d['assegnatoA'] == "Tutti";
          }).map((s) => s.id).toList();

          return StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('scadenze').snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              
              DateTime ora = DateTime.now();
              var docs = snap.data!.docs.where((d) {
                String tit = (d['titolo'] ?? "").toString().toLowerCase();
                String cli = (d['cliente'] ?? "").toString().toLowerCase();
                return vIds.contains(d['id_sezione']?.toString() ?? "") && (tit.contains(search) || cli.contains(search));
              }).toList();

              var attive = docs.where((d) => !(d['completata'] ?? false) && (d['data'] as Timestamp).toDate().isAfter(ora)).toList();
              var storico = docs.where((d) => (d['completata'] ?? false)).toList();
              var scadute = docs.where((d) => !(d['completata'] ?? false) && (d['data'] as Timestamp).toDate().isBefore(ora)).toList();

              return TabBarView(
                controller: _tabController,
                children: [
                  _buildSimpleList(attive, Colors.blue),
                  _buildSimpleList(storico, Colors.green),
                  _buildSimpleList(scadute, Colors.red),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildSimpleList(List<QueryDocumentSnapshot> docs, Color col) {
    docs.sort((a, b) => (a['data'] as Timestamp).compareTo(b['data'] as Timestamp));
    return ListView.builder(
      itemCount: docs.length, 
      itemBuilder: (context, i) {
        var d = docs[i];
        var data = d.data() as Map;
        DateTime scad = (data['data'] as Timestamp).toDate();
        bool comp = data['completata'] ?? false;
        return ListTile(
          leading: Checkbox(value: comp, onChanged: (v) => d.reference.update({'completata': v})), 
          title: Text(data['titolo'] ?? 'N/A', style: const TextStyle(fontWeight: FontWeight.bold)), 
          subtitle: Text("${data['cliente'] ?? 'N/A'} - ${DateFormat('dd/MM/yy HH:mm').format(scad)}"),
          trailing: Icon(Icons.circle, color: col, size: 12),
        );
      }
    );
  }
}