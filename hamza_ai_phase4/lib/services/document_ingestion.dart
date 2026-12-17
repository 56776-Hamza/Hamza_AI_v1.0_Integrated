import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:xml/xml.dart';
import '../data/local_database.dart';

class DocumentIngestion {
  final _db = LocalDatabase.instance;

  Future<String?> importDocument() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['pdf','docx','txt','md'], withData: false);
    if (result == null || result.files.isEmpty) return null;
    final f=result.files.single; final path=f.path;
    if(path==null) throw Exception('Could not access selected file path.');
    final file=File(path); final bytes=await file.readAsBytes();
    final ext=(f.extension??'').toLowerCase();
    final pages=await _extract(bytes,ext);
    final allText=pages.map((p)=>p.text).join('\n');
    if(allText.trim().isEmpty) throw Exception('No extractable text found. Scanned PDFs need a local OCR engine, which is not included yet.');
    final digest=sha256.convert(bytes).toString();
    final chunks=<Map<String,Object?>>[]; int index=0;
    for(final page in pages){
      final parts=_chunk(page.text,900,120);
      for(final part in parts){chunks.add({'index':index++,'page':page.page,'content':part,'embedding':null});}
    }
    await _db.saveDocument(id:_db.newId(),name:f.name,path:path,type:ext,size:bytes.length,hash:digest,chunks:chunks);
    return f.name;
  }

  Future<List<_PageText>> _extract(List<int> bytes,String ext) async {
    if(ext=='pdf'){
      final doc=PdfDocument(inputBytes:bytes); final out=<_PageText>[];
      for(int i=0;i<doc.pages.count;i++){
        final text=PdfTextExtractor(doc).extractText(startPageIndex:i,endPageIndex:i);
        out.add(_PageText(i+1,text));
      }
      doc.dispose(); return out;
    }
    if(ext=='txt'||ext=='md') return [_PageText(1,utf8.decode(bytes,allowMalformed:true))];
    if(ext=='docx'){
      final archive=ZipDecoder().decodeBytes(bytes);
      final entry=archive.files.where((e)=>e.name=='word/document.xml').firstOrNull;
      if(entry==null) throw Exception('DOCX document.xml not found.');
      final xml=XmlDocument.parse(utf8.decode(entry.content as List<int>));
      final paragraphs=xml.findAllElements('w:p').map((p)=>p.findAllElements('w:t').map((t)=>t.innerText).join()).where((s)=>s.trim().isNotEmpty).join('\n');
      return [_PageText(1,paragraphs)];
    }
    throw Exception('Unsupported file type: $ext');
  }

  List<String> _chunk(String text,int size,int overlap){
    final normalized=text.replaceAll(RegExp(r'\s+'),' ').trim(); if(normalized.isEmpty)return [];
    final out=<String>[]; int start=0;
    while(start<normalized.length){int end=(start+size).clamp(0,normalized.length); if(end<normalized.length){final boundary=normalized.lastIndexOf(' ',end); if(boundary>start+size~/2)end=boundary;}
      out.add(normalized.substring(start,end).trim()); if(end>=normalized.length)break; start=(end-overlap).clamp(0,normalized.length);
    }
    return out;
  }
}

class _PageText { _PageText(this.page,this.text); final int page; final String text; }
