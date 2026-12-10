import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_frontend/screens/academic/kelas/file_viewer_screen.dart';

void main() {
  group('detectFileCategory', () {
    test('mendeteksi file presentasi dan Office dengan benar', () {
      expect(detectFileCategory('Materi.ppt'), ViewerFileCategory.office);
      expect(detectFileCategory('Presentasi_Akhir.PPTX'), ViewerFileCategory.office);
      expect(detectFileCategory('Laporan.docx'), ViewerFileCategory.office);
      expect(detectFileCategory('Rekap.xlsx'), ViewerFileCategory.office);
      expect(detectFileCategory('Slide.odp'), ViewerFileCategory.office);
    });

    test('mendeteksi file video dan audio dengan benar', () {
      expect(detectFileCategory('demo_aplikasi.mp4'), ViewerFileCategory.video);
      expect(detectFileCategory('rekaman.MOV'), ViewerFileCategory.video);
      expect(detectFileCategory('kuliah.mkv'), ViewerFileCategory.video);
      expect(detectFileCategory('klip.webm?token=abc'), ViewerFileCategory.video);
      expect(detectFileCategory('presentasi.mp3'), ViewerFileCategory.audio);
      expect(detectFileCategory('suara.m4a'), ViewerFileCategory.audio);
    });

    test('mendeteksi pdf, gambar, svg, teks/kode, dan arsip', () {
      expect(detectFileCategory('modul.pdf'), ViewerFileCategory.pdf);
      expect(detectFileCategory('foto.jpg'), ViewerFileCategory.image);
      expect(detectFileCategory('diagram.svg'), ViewerFileCategory.svg);
      expect(detectFileCategory('query.sql'), ViewerFileCategory.text);
      expect(detectFileCategory('config.json'), ViewerFileCategory.text);
      expect(detectFileCategory('source.zip'), ViewerFileCategory.archive);
      expect(detectFileCategory('berkas.bin'), ViewerFileCategory.other);
    });
  });

  group('mimeTypeForFile & sanitizeViewerFileName', () {
    test('mengembalikan MIME type yang sesuai', () {
      expect(
        mimeTypeForFile('slide.pptx'),
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      );
      expect(mimeTypeForFile('video.mp4'), 'video/mp4');
      expect(mimeTypeForFile('audio.mp3'), 'audio/mpeg');
      expect(mimeTypeForFile('dokumen.pdf'), 'application/pdf');
      expect(mimeTypeForFile('arsip.zip'), 'application/zip');
    });

    test('membersihkan karakter tidak valid dari nama file', () {
      expect(sanitizeViewerFileName('Tugas: Bab 1/2?.pptx'), 'Tugas_ Bab 1_2_.pptx');
      expect(sanitizeViewerFileName('   '), 'berkas_tugas');
    });
  });

  group('isValidFileBytes', () {
    test('memvalidasi PDF dan menolak halaman HTML error berkedok 200', () {
      final validPdf = Uint8List.fromList(utf8.encode('%PDF-1.7\n...'));
      final fakeHtml = Uint8List.fromList(utf8.encode('<!DOCTYPE html><html>404</html>'));

      expect(isValidFileBytes('modul.pdf', validPdf), isTrue);
      expect(isValidFileBytes('modul.pdf', fakeHtml), isFalse);
      expect(isValidFileBytes('slide.pptx', fakeHtml), isFalse);
      expect(isValidFileBytes('index.html', fakeHtml), isTrue);
      expect(isValidFileBytes('kosong.mp4', Uint8List(0)), isFalse);
    });
  });

  group('buildOfficeEmbedUrl', () {
    test('membentuk URL Office Online dan fallback Google Docs hanya untuk HTTPS publik', () {
      const publicUrl = 'https://res.cloudinary.com/demo/raw/upload/materi.pptx';
      expect(
        buildOfficeEmbedUrl(publicUrl),
        'https://view.officeapps.live.com/op/embed.aspx?src=https%3A%2F%2Fres.cloudinary.com%2Fdemo%2Fraw%2Fupload%2Fmateri.pptx',
      );
      expect(
        buildOfficeEmbedUrl(publicUrl, useGoogleFallback: true),
        'https://docs.google.com/gview?embedded=true&url=https%3A%2F%2Fres.cloudinary.com%2Fdemo%2Fraw%2Fupload%2Fmateri.pptx',
      );
      expect(buildOfficeEmbedUrl('http://localhost:3000/uploads/materi.pptx'), isNull);
      expect(buildOfficeEmbedUrl('http://example.com/materi.pptx'), isNull);
    });
  });
}
