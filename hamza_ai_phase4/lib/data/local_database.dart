import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class LocalDatabase {
  LocalDatabase._();
  static final LocalDatabase instance = LocalDatabase._();
  Database? _db;

  Future<void> initialize() async {
    if (kIsWeb) throw UnsupportedError('Web database adapter is not configured.');
    if (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final support = await getApplicationSupportDirectory();
    final dir = p.join(support.path, 'HamzaAI', 'data');
    await Directory(dir).create(recursive: true);
    _db = await openDatabase(p.join(dir, 'hamza_ai.db'), version: 3,
      onConfigure: (db) async { await db.execute('PRAGMA foreign_keys = ON'); await db.execute('PRAGMA journal_mode = WAL'); },
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE conversations (id TEXT PRIMARY KEY, title TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, archived INTEGER NOT NULL DEFAULT 0)');
        await db.execute("CREATE TABLE messages (id TEXT PRIMARY KEY, conversation_id TEXT NOT NULL, role TEXT NOT NULL CHECK(role IN ('system','user','assistant')), content TEXT NOT NULL, created_at TEXT NOT NULL, FOREIGN KEY(conversation_id) REFERENCES conversations(id) ON DELETE CASCADE)");
        await db.execute('CREATE INDEX idx_messages_conversation ON messages(conversation_id, created_at)');
        await db.execute("CREATE TABLE memories (id TEXT PRIMARY KEY, content TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'general', created_at TEXT NOT NULL, updated_at TEXT NOT NULL)");
        await _createKnowledgeTables(db);
        await _createSkydiveTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createKnowledgeTables(db);
        if (oldVersion < 3) await _createSkydiveTables(db);
      },
    );
  }

  Future<void> _createKnowledgeTables(Database db) async {
    await db.execute("CREATE TABLE documents (id TEXT PRIMARY KEY, name TEXT NOT NULL, file_path TEXT NOT NULL, file_type TEXT NOT NULL, file_size INTEGER NOT NULL DEFAULT 0, content_hash TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'indexed', created_at TEXT NOT NULL, updated_at TEXT NOT NULL)");
    await db.execute('CREATE TABLE document_chunks (id TEXT PRIMARY KEY, document_id TEXT NOT NULL, chunk_index INTEGER NOT NULL, page_number INTEGER, content TEXT NOT NULL, embedding_json TEXT, FOREIGN KEY(document_id) REFERENCES documents(id) ON DELETE CASCADE)');
    await db.execute('CREATE INDEX idx_chunks_document ON document_chunks(document_id, chunk_index)');
  }

  Future<void> _createSkydiveTables(Database db) async {
    await db.execute("CREATE TABLE skydive_tasks (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, status TEXT NOT NULL CHECK (status IN ('active','queued','done')), created_at TEXT NOT NULL, updated_at TEXT NOT NULL)");
    await db.execute('CREATE TABLE skydive_notes (id INTEGER PRIMARY KEY AUTOINCREMENT, task_id INTEGER, content TEXT NOT NULL, created_at TEXT NOT NULL)');
    await db.execute('CREATE TABLE skydive_app_notes (id INTEGER PRIMARY KEY AUTOINCREMENT, app_key TEXT NOT NULL, app_name TEXT NOT NULL, content TEXT NOT NULL, created_at TEXT NOT NULL)');
    await db.execute('CREATE INDEX idx_skydive_app_notes_key ON skydive_app_notes(app_key)');
    await db.execute('CREATE TABLE skydive_runs (id TEXT PRIMARY KEY, request TEXT NOT NULL, mode TEXT NOT NULL, provider TEXT NOT NULL, status TEXT NOT NULL, summary TEXT NOT NULL, timings_json TEXT NOT NULL, created_at TEXT NOT NULL)');
  }

  Database get db { final d = _db; if (d == null) throw StateError('Database not initialized'); return d; }
  String newId() => DateTime.now().microsecondsSinceEpoch.toString();
  String now() => DateTime.now().toUtc().toIso8601String();

  Future<String> createConversation({String title='New conversation'}) async {
    final id=newId(), t=now(); await db.insert('conversations', {'id':id,'title':title,'created_at':t,'updated_at':t}); return id;
  }
  Future<List<Map<String,Object?>>> getConversations()=>db.query('conversations',where:'archived=0',orderBy:'updated_at DESC');
  Future<void> renameConversation(String id,String title)=>db.update('conversations',{'title':title,'updated_at':now()},where:'id=?',whereArgs:[id]);
  Future<void> deleteConversation(String id)=>db.delete('conversations',where:'id=?',whereArgs:[id]);
  Future<void> addMessage({required String conversationId,required String role,required String content}) async {
    final t=now(); await db.insert('messages',{'id':newId(),'conversation_id':conversationId,'role':role,'content':content,'created_at':t});
    await db.update('conversations',{'updated_at':t},where:'id=?',whereArgs:[conversationId]);
    if(role=='user') { final r=await db.query('conversations',columns:['title'],where:'id=?',whereArgs:[conversationId],limit:1); if(r.isNotEmpty&&r.first['title']=='New conversation'){final s=content.replaceAll(RegExp(r'\s+'),' ').trim(); await renameConversation(conversationId,s.length>42?'${s.substring(0,42)}…':s);} }
  }
  Future<List<Map<String,Object?>>> getMessages(String id)=>db.query('messages',where:'conversation_id=?',whereArgs:[id],orderBy:'created_at ASC');
  Future<void> addMemory(String content,{String category='general'}) async { final t=now(); await db.insert('memories',{'id':newId(),'content':content.trim(),'category':category,'created_at':t,'updated_at':t}); }
  Future<List<Map<String,Object?>>> getMemories()=>db.query('memories',orderBy:'updated_at DESC');
  Future<void> deleteMemory(String id)=>db.delete('memories',where:'id=?',whereArgs:[id]);

  Future<void> saveDocument({required String id,required String name,required String path,required String type,required int size,required String hash,required List<Map<String,Object?>> chunks}) async {
    await db.transaction((txn) async {
      await txn.insert('documents',{'id':id,'name':name,'file_path':path,'file_type':type,'file_size':size,'content_hash':hash,'status':'indexed','created_at':now(),'updated_at':now()});
      for(final c in chunks){ await txn.insert('document_chunks',{'id':newId(),'document_id':id,'chunk_index':c['index'],'page_number':c['page'],'content':c['content'],'embedding_json':c['embedding']==null?null:jsonEncode(c['embedding'])}); }
    });
  }
  Future<List<Map<String,Object?>>> getDocuments()=>db.query('documents',orderBy:'created_at DESC');
  Future<void> deleteDocument(String id)=>db.delete('documents',where:'id=?',whereArgs:[id]);
  Future<List<Map<String,Object?>>> searchChunks(String query,{int limit=6}) async {
    final terms=query.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((s)=>s.length>2).toSet().take(12).toList();
    if(terms.isEmpty)return [];
    final sql='SELECT c.id,c.document_id,c.page_number,c.content,d.name FROM document_chunks c JOIN documents d ON d.id=c.document_id WHERE ${List.filled(terms.length,"LOWER(c.content) LIKE ?").join(' OR ')}';
    final rows=await db.rawQuery(sql,terms.map((t)=>'%$t%').toList());
    int score(Map<String,Object?> r)=>terms.where((t)=>(r['content'] as String).toLowerCase().contains(t)).length;
    rows.sort((a,b)=>score(b).compareTo(score(a)));
    return rows.take(limit).toList();
  }

  // --- Skydive Tasks, Notes, Per-App Notes & Run Telemetry ---

  static String normalizeAppKey(String name) {
    var k = name.trim().toLowerCase();
    for (final s in const ['.app', '.exe']) {
      if (k.endsWith(s)) k = k.substring(0, k.length - s.length);
    }
    return k.trim();
  }

  Future<int> addSkydiveTask(String title, {bool activate = false}) async {
    final t = now();
    final active = await getActiveSkydiveTask();
    final status = (activate || active == null) ? 'active' : 'queued';
    if (status == 'active') {
      await db.update('skydive_tasks', {'status': 'queued', 'updated_at': t}, where: "status='active'");
    }
    return db.insert('skydive_tasks', {'title': title.trim(), 'status': status, 'created_at': t, 'updated_at': t});
  }

  Future<Map<String, Object?>?> getActiveSkydiveTask() async {
    final rows = await db.query('skydive_tasks', where: "status='active'", orderBy: 'updated_at DESC', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> getSkydiveTasks() => db.query('skydive_tasks', orderBy: 'id DESC');

  Future<void> activateSkydiveTask(int id) async {
    final t = now();
    await db.update('skydive_tasks', {'status': 'queued', 'updated_at': t}, where: "status='active'");
    await db.update('skydive_tasks', {'status': 'active', 'updated_at': t}, where: 'id=?', whereArgs: [id]);
  }

  Future<void> completeSkydiveTask(int id) async {
    await db.update('skydive_tasks', {'status': 'done', 'updated_at': now()}, where: 'id=?', whereArgs: [id]);
  }

  Future<void> deleteSkydiveTask(int id) => db.delete('skydive_tasks', where: 'id=?', whereArgs: [id]);

  Future<void> addSkydiveNote(String content, {int? taskId}) async {
    final active = taskId ?? (await getActiveSkydiveTask())?['id'] as int?;
    await db.insert('skydive_notes', {'task_id': active, 'content': content.trim(), 'created_at': now()});
  }

  Future<List<Map<String, Object?>>> getSkydiveNotes({int limit = 15}) =>
      db.query('skydive_notes', orderBy: 'id DESC', limit: limit);

  Future<void> deleteSkydiveNote(int id) => db.delete('skydive_notes', where: 'id=?', whereArgs: [id]);

  Future<void> addAppNote(String appName, String content) async {
    final cleanApp = appName.trim();
    final cleanContent = content.trim();
    if (cleanApp.isEmpty || cleanContent.isEmpty) {
      throw ArgumentError('App name and note content cannot be empty.');
    }
    if (cleanContent.length > 200) throw ArgumentError('Per-app note max length is 200 characters.');
    final key = normalizeAppKey(cleanApp);
    final existing = await db.query('skydive_app_notes', where: 'app_key=?', whereArgs: [key]);
    if (existing.length >= 5) throw StateError('At most 5 notes per app.');
    final allApps = await db.rawQuery('SELECT DISTINCT app_key FROM skydive_app_notes');
    if (existing.isEmpty && allApps.length >= 10) throw StateError('Notes are kept for at most 10 apps.');
    await db.insert('skydive_app_notes', {
      'app_key': key,
      'app_name': cleanApp,
      'content': cleanContent,
      'created_at': now(),
    });
  }

  Future<List<Map<String, Object?>>> getAllAppNotes() =>
      db.query('skydive_app_notes', orderBy: 'app_name ASC, id ASC');

  Future<List<String>> getAppNotesForWindow(String? windowTitle) async {
    if (windowTitle == null || windowTitle.trim().isEmpty) return const [];
    final lowerTitle = windowTitle.toLowerCase();
    final rows = await db.query('skydive_app_notes', orderBy: 'id ASC');
    return rows
        .where((r) => lowerTitle.contains((r['app_key'] as String).toLowerCase()))
        .map((r) => r['content'] as String)
        .take(5)
        .toList();
  }

  Future<void> deleteAppNote(int id) => db.delete('skydive_app_notes', where: 'id=?', whereArgs: [id]);

  Future<void> saveSkydiveRun({
    required String id,
    required String request,
    required String mode,
    required String provider,
    required String status,
    required String summary,
    required List<Map<String, dynamic>> timings,
  }) async {
    await db.insert('skydive_runs', {
      'id': id,
      'request': request,
      'mode': mode,
      'provider': provider,
      'status': status,
      'summary': summary,
      'timings_json': jsonEncode(timings),
      'created_at': now(),
    });
  }

  Future<List<Map<String, Object?>>> getSkydiveRuns({int limit = 30}) =>
      db.query('skydive_runs', orderBy: 'created_at DESC', limit: limit);
}
