import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartPdfSuiteApp());
}

class SmartPdfSuiteApp extends StatelessWidget {
  const SmartPdfSuiteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'منصة الصور وملفات PDF (v3)',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF16325C),
        scaffoldBackgroundColor: const Color(0xFFF3F5F8),
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const HomeScreen(),
    );
  }
}

// ==========================================================
// نماذج البيانات والإعدادات
// ==========================================================
class ImageItem {
  final String name;
  final Uint8List bytes;
  final String ext;
  bool selected;
  int rotation; // 0, 90, 180, 270
  String dims;

  ImageItem({
    required this.name,
    required this.bytes,
    required this.ext,
    this.selected = true,
    this.rotation = 0,
    this.dims = '-',
  });
}

class PdfItem {
  final String name;
  final Uint8List bytes;
  bool selected;
  int origBytes;
  int? newBytes;
  String status;

  PdfItem({
    required this.name,
    required this.bytes,
    this.selected = true,
    required this.origBytes,
    this.newBytes,
    this.status = 'جاهز',
  });
}

class AppSettings {
  String compressedSuffix = '_compressed';
  int defaultImgQuality = 85;
  double defaultMarginPt = 24.0;
  int imgMaxDim = 2200;
  bool autoRotateExif = true;
  bool imgUseTargetSize = false;
  double imgTargetMB = 0.95;
  double pdfTargetMB = 0.95;
  int pdfManualDpi = 120;
  int pdfManualQuality = 65;
  int pdfMinQuality = 28;
  int pdfMinDim = 720;
  bool pdfGrayscaleDefault = false;
  bool skipDuplicateCopies = true;
  bool autoZipBatchOutput = false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    compressedSuffix = p.getString('compressedSuffix') ?? '_compressed';
    defaultImgQuality = p.getInt('defaultImgQuality') ?? 85;
    defaultMarginPt = p.getDouble('defaultMarginPt') ?? 24.0;
    imgMaxDim = p.getInt('imgMaxDim') ?? 2200;
    autoRotateExif = p.getBool('autoRotateExif') ?? true;
    imgUseTargetSize = p.getBool('imgUseTargetSize') ?? false;
    imgTargetMB = p.getDouble('imgTargetMB') ?? 0.95;
    pdfTargetMB = p.getDouble('pdfTargetMB') ?? 0.95;
    pdfManualDpi = p.getInt('pdfManualDpi') ?? 120;
    pdfManualQuality = p.getInt('pdfManualQuality') ?? 65;
    pdfMinQuality = p.getInt('pdfMinQuality') ?? 28;
    pdfMinDim = p.getInt('pdfMinDim') ?? 720;
    pdfGrayscaleDefault = p.getBool('pdfGrayscaleDefault') ?? false;
    skipDuplicateCopies = p.getBool('skipDuplicateCopies') ?? true;
    autoZipBatchOutput = p.getBool('autoZipBatchOutput') ?? false;
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('compressedSuffix', compressedSuffix);
    await p.setInt('defaultImgQuality', defaultImgQuality);
    await p.setDouble('defaultMarginPt', defaultMarginPt);
    await p.setInt('imgMaxDim', imgMaxDim);
    await p.setBool('autoRotateExif', autoRotateExif);
    await p.setBool('imgUseTargetSize', imgUseTargetSize);
    await p.setDouble('imgTargetMB', imgTargetMB);
    await p.setDouble('pdfTargetMB', pdfTargetMB);
    await p.setInt('pdfManualDpi', pdfManualDpi);
    await p.setInt('pdfManualQuality', pdfManualQuality);
    await p.setInt('pdfMinQuality', pdfMinQuality);
    await p.setInt('pdfMinDim', pdfMinDim);
    await p.setBool('pdfGrayscaleDefault', pdfGrayscaleDefault);
    await p.setBool('skipDuplicateCopies', skipDuplicateCopies);
    await p.setBool('autoZipBatchOutput', autoZipBatchOutput);
  }

  Future<void> reset() async {
    final def = AppSettings();
    compressedSuffix = def.compressedSuffix;
    defaultImgQuality = def.defaultImgQuality;
    defaultMarginPt = def.defaultMarginPt;
    imgMaxDim = def.imgMaxDim;
    autoRotateExif = def.autoRotateExif;
    imgUseTargetSize = def.imgUseTargetSize;
    imgTargetMB = def.imgTargetMB;
    pdfTargetMB = def.pdfTargetMB;
    pdfManualDpi = def.pdfManualDpi;
    pdfManualQuality = def.pdfManualQuality;
    pdfMinQuality = def.pdfMinQuality;
    pdfMinDim = def.pdfMinDim;
    pdfGrayscaleDefault = def.pdfGrayscaleDefault;
    skipDuplicateCopies = def.skipDuplicateCopies;
    autoZipBatchOutput = def.autoZipBatchOutput;
    await save();
  }
}

// ==========================================================
// دوال مساعدة (الترتيب الطبيعي + محرك بناء وضغط PDF)
// ==========================================================
const Set<String> kImageExts = {
  'jpg',
  'jpeg',
  'png',
  'webp',
  'bmp',
  'gif',
  'tif',
  'tiff',
  'ico',
};

String getExt(String name) {
  final idx = name.lastIndexOf('.');
  if (idx < 0 || idx == name.length - 1) return '';
  return name.substring(idx + 1).toLowerCase();
}

String getBaseName(String name) {
  final slash = math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
  final onlyName = slash >= 0 ? name.substring(slash + 1) : name;
  final dot = onlyName.lastIndexOf('.');
  return dot > 0 ? onlyName.substring(0, dot) : onlyName;
}

String naturalSortKey(String text) {
  return text.replaceAllMapped(
    RegExp(r'\d+'),
    (m) => m.group(0)!.padLeft(10, '0'),
  );
}

bool isDuplicateCopyName(String name, bool enabled) {
  if (!enabled) return false;
  final base = getBaseName(name);
  return RegExp(r'\s*\(\d+\)$').hasMatch(base);
}

String formatSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(1)} KB';
}

Future<Uint8List> buildPdfFromImages({
  required List<Uint8List> imageBytesList,
  required List<int> rotations,
  required String pageMode,
  required int quality,
  required int maxDim,
  required bool grayscale,
  required bool autoRotateExif,
  required double marginPt,
}) async {
  final doc = pw.Document();

  for (int i = 0; i < imageBytesList.length; i++) {
    img.Image? decoded = img.decodeImage(imageBytesList[i]);
    if (decoded == null) continue;

    if (autoRotateExif) {
      decoded = img.bakeOrientation(decoded);
    }
    final rot = (i < rotations.length) ? (rotations[i] % 360) : 0;
    if (rot != 0) {
      decoded = img.copyRotate(decoded, angle: rot);
    }
    if (maxDim > 0 && (decoded.width > maxDim || decoded.height > maxDim)) {
      if (decoded.width >= decoded.height) {
        decoded = img.copyResize(decoded, width: maxDim);
      } else {
        decoded = img.copyResize(decoded, height: maxDim);
      }
    }
    if (grayscale) {
      decoded = img.grayscale(decoded);
    }

    final jpgBytes = Uint8List.fromList(
      img.encodeJpg(decoded, quality: quality.clamp(15, 100)),
    );
    final pwImg = pw.MemoryImage(jpgBytes);

    PdfPageFormat format;
    if (pageMode == 'A4_PORTRAIT') {
      format = PdfPageFormat.a4;
    } else if (pageMode == 'A4_LANDSCAPE') {
      format = PdfPageFormat.a4.landscape;
    } else if (pageMode == 'LETTER_PORTRAIT') {
      format = PdfPageFormat.letter;
    } else if (pageMode == 'A4_AUTO') {
      format = decoded.width > decoded.height
          ? PdfPageFormat.a4.landscape
          : PdfPageFormat.a4;
    } else {
      format = PdfPageFormat(decoded.width * 0.75, decoded.height * 0.75);
    }

    final appliedMargin = pageMode == 'ORIGINAL' ? 0.0 : marginPt;

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.all(appliedMargin),
        build: (ctx) => pw.Center(
          child: pw.Image(pwImg, fit: pw.BoxFit.contain),
        ),
      ),
    );
  }

  return doc.save();
}

Future<Uint8List> buildPdfWithTargetSize({
  required List<Uint8List> imageBytesList,
  required List<int> rotations,
  required String pageMode,
  required int startQuality,
  required int startMaxDim,
  required bool grayscale,
  required bool autoRotateExif,
  required double marginPt,
  required int targetBytes,
  required int minQuality,
  required int minDim,
}) async {
  if (targetBytes <= 0) {
    return buildPdfFromImages(
      imageBytesList: imageBytesList,
      rotations: rotations,
      pageMode: pageMode,
      quality: startQuality,
      maxDim: startMaxDim,
      grayscale: grayscale,
      autoRotateExif: autoRotateExif,
      marginPt: marginPt,
    );
  }

  final int curDim = startMaxDim > 0 ? startMaxDim : 1800;
  Uint8List best = await buildPdfFromImages(
    imageBytesList: imageBytesList,
    rotations: rotations,
    pageMode: pageMode,
    quality: startQuality,
    maxDim: curDim,
    grayscale: grayscale,
    autoRotateExif: autoRotateExif,
    marginPt: marginPt,
  );
  if (best.length <= targetBytes) return best;

  final clampedMinQ = minQuality.clamp(15, 85);
  final clampedMinDim = minDim.clamp(500, 2000);
  final qSteps = [70, 58, 48, 38, 30, 22];
  final dimSteps = [1500, 1280, 1080, 900, 760, 640];

  for (final q in qSteps) {
    if (q >= startQuality || q < clampedMinQ) continue;
    final attempt = await buildPdfFromImages(
      imageBytesList: imageBytesList,
      rotations: rotations,
      pageMode: pageMode,
      quality: q,
      maxDim: curDim,
      grayscale: grayscale,
      autoRotateExif: autoRotateExif,
      marginPt: marginPt,
    );
    if (attempt.length < best.length) best = attempt;
    if (attempt.length <= targetBytes) return attempt;
  }

  for (final d in dimSteps) {
    if (d >= curDim || d < clampedMinDim) continue;
    for (final q in [math.max(clampedMinQ, 65), math.max(clampedMinQ, 45), clampedMinQ]) {
      final attempt = await buildPdfFromImages(
        imageBytesList: imageBytesList,
        rotations: rotations,
        pageMode: pageMode,
        quality: q,
        maxDim: d,
        grayscale: grayscale,
        autoRotateExif: autoRotateExif,
        marginPt: marginPt,
      );
      if (attempt.length < best.length) best = attempt;
      if (attempt.length <= targetBytes) return attempt;
    }
  }

  return best;
}

// ==========================================================
// الشاشة الرئيسية ذات الـ 3 تبويبات
// ==========================================================
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final AppSettings _settings = AppSettings();

  // بيانات التبويب 1 (الصور)
  final List<ImageItem> _images = [];
  final TextEditingController _imgFileNameCtrl = TextEditingController(text: 'ملف_الصور');
  String _pageMode = 'A4_AUTO';
  int _imgQuality = 85;
  bool _imgUseTarget = false;
  double _imgTargetMB = 0.95;
  bool _imgWhiteMargin = true;
  bool _imgGrayscale = false;
  bool _imgSeparate = false;

  // بيانات التبويب 2 (ضغط PDF)
  final List<PdfItem> _pdfs = [];
  int _pdfModeIndex = 0; // 0: Smart target, 1: Manual, 2: Email <1MB, 3: Balanced, 4: High
  double _pdfTargetMB = 0.95;
  int _pdfDpi = 120;
  int _pdfQuality = 65;
  bool _pdfGrayscale = false;
  bool _pdfMergeAll = false;

  // حالة التنفيذ
  bool _busy = false;
  String _busyMsg = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    await _settings.load();
    if (!mounted) return;
    setState(() {
      _imgQuality = _settings.defaultImgQuality;
      _imgUseTarget = _settings.imgUseTargetSize;
      _imgTargetMB = _settings.imgTargetMB;
      _imgWhiteMargin = _settings.defaultMarginPt > 0;
      _pdfTargetMB = _settings.pdfTargetMB;
      _pdfDpi = _settings.pdfManualDpi;
      _pdfQuality = _settings.pdfManualQuality;
      _pdfGrayscale = _settings.pdfGrayscaleDefault;
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _imgFileNameCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : const Color(0xFF16325C),
      ),
    );
  }

  // استيراد صور أو ملفات ZIP (مع توجيه ذكي للـ PDF داخل الـ ZIP)
  Future<void> _pickImagesOrZip({bool zipOnly = false}) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: zipOnly
            ? ['zip']
            : [...kImageExts, 'zip', 'pdf'],
      );
      if (files.isEmpty) return;

      setState(() {
        _busy = true;
        _busyMsg = 'جاري قراءة الملفات...';
      });

      int addedImgs = 0;
      int routedPdfs = 0;

      for (final f in files) {
        final bytes = await f.readAsBytes();
        final ext = getExt(f.name);
        if (ext == 'zip') {
          final res = _extractZipBytes(bytes, f.name);
          addedImgs += res.$1;
          routedPdfs += res.$2;
        } else if (ext == 'pdf') {
          if (!isDuplicateCopyName(f.name, _settings.skipDuplicateCopies)) {
            _pdfs.add(PdfItem(name: f.name, bytes: bytes, origBytes: bytes.length));
            routedPdfs++;
          }
        } else if (kImageExts.contains(ext)) {
          if (!isDuplicateCopyName(f.name, _settings.skipDuplicateCopies)) {
            _addSingleImageBytes(f.name, bytes, ext);
            addedImgs++;
          }
        }
      }

      setState(() => _busy = false);
      if (routedPdfs > 0) {
        _showSnack('تم إضافة $addedImgs صورة، وتوجيه $routedPdfs ملف PDF لتبويب الضغط تلقائياً.');
      } else {
        _showSnack('تم إضافة $addedImgs صورة بنجاح.');
      }
    } catch (e) {
      setState(() => _busy = false);
      _showSnack('حدث خطأ أثناء الاستيراد: $e', isError: true);
    }
  }

  Future<void> _pickPdfsOrZip({bool zipOnly = false}) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: zipOnly ? ['zip'] : ['pdf', 'zip'],
      );
      if (files.isEmpty) return;

      setState(() {
        _busy = true;
        _busyMsg = 'جاري تحميل ملفات PDF...';
      });

      int addedPdfs = 0;
      for (final f in files) {
        final bytes = await f.readAsBytes();
        final ext = getExt(f.name);
        if (ext == 'zip') {
          final res = _extractZipBytes(bytes, f.name, pdfsOnly: true);
          addedPdfs += res.$2;
        } else if (ext == 'pdf') {
          if (!isDuplicateCopyName(f.name, _settings.skipDuplicateCopies)) {
            _pdfs.add(PdfItem(name: f.name, bytes: bytes, origBytes: bytes.length));
            addedPdfs++;
          }
        }
      }

      setState(() => _busy = false);
      _showSnack('تم إضافة $addedPdfs ملف PDF.');
    } catch (e) {
      setState(() => _busy = false);
      _showSnack('حدث خطأ: $e', isError: true);
    }
  }

  (int, int) _extractZipBytes(Uint8List zipBytes, String zipName, {bool pdfsOnly = false}) {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final entries = archive.files.where((e) => e.isFile && !e.name.contains('__MACOSX/')).toList()
      ..sort((a, b) => naturalSortKey(a.name).compareTo(naturalSortKey(b.name)));

    int imgs = 0;
    int pdfs = 0;
    for (final entry in entries) {
      final cleanName = entry.name.split('/').last;
      if (cleanName.isEmpty || isDuplicateCopyName(cleanName, _settings.skipDuplicateCopies)) {
        continue;
      }
      final ext = getExt(cleanName);
      final data = Uint8List.fromList(entry.content as List<int>);
      if (ext == 'pdf') {
        _pdfs.add(PdfItem(name: cleanName, bytes: data, origBytes: data.length));
        pdfs++;
      } else if (!pdfsOnly && kImageExts.contains(ext)) {
        _addSingleImageBytes(cleanName, data, ext);
        imgs++;
      }
    }
    if (imgs > 0 && (_imgFileNameCtrl.text.trim().isEmpty || _imgFileNameCtrl.text.trim() == 'ملف_الصور')) {
      _imgFileNameCtrl.text = getBaseName(zipName);
    }
    return (imgs, pdfs);
  }

  void _addSingleImageBytes(String name, Uint8List bytes, String ext) {
    String dims = '-';
    try {
      final info = img.findDecoderForData(bytes)?.startDecode(bytes);
      if (info != null) {
        dims = '${info.width}×${info.height}';
      }
    } catch (_) {}
    _images.add(ImageItem(name: name, bytes: bytes, ext: ext.toUpperCase(), dims: dims));
  }

  // تنفيذ تحويل الصور إلى PDF
  Future<void> _generateImagesPdf() async {
    final selected = _images.where((e) => e.selected).toList();
    if (selected.isEmpty) {
      _showSnack('يرجى إضافة وتحديد صورة واحدة على الأقل.', isError: true);
      return;
    }

    setState(() {
      _busy = true;
      _busyMsg = 'جاري إنشاء ملف PDF من الصور...';
    });

    try {
      final dir = await getTemporaryDirectory();
      final targetBytes = _imgUseTarget ? (_imgTargetMB * 1024 * 1024).round() : 0;
      final marginPt = _imgWhiteMargin ? _settings.defaultMarginPt : 0.0;
      final List<File> outFiles = [];

      if (_imgSeparate) {
        for (int i = 0; i < selected.length; i++) {
          setState(() => _busyMsg = 'معالجة صورة ${i + 1} من ${selected.length}...');
          final item = selected[i];
          final pdfBytes = await buildPdfWithTargetSize(
            imageBytesList: [item.bytes],
            rotations: [item.rotation],
            pageMode: _pageMode,
            startQuality: _imgQuality,
            startMaxDim: _settings.imgMaxDim,
            grayscale: _imgGrayscale,
            autoRotateExif: _settings.autoRotateExif,
            marginPt: marginPt,
            targetBytes: targetBytes,
            minQuality: _settings.pdfMinQuality,
            minDim: _settings.pdfMinDim,
          );
          final outFile = File('${dir.path}/${getBaseName(item.name)}.pdf');
          await outFile.writeAsBytes(pdfBytes);
          outFiles.add(outFile);
        }
      } else {
        final pdfBytes = await buildPdfWithTargetSize(
          imageBytesList: selected.map((e) => e.bytes).toList(),
          rotations: selected.map((e) => e.rotation).toList(),
          pageMode: _pageMode,
          startQuality: _imgQuality,
          startMaxDim: _settings.imgMaxDim,
          grayscale: _imgGrayscale,
          autoRotateExif: _settings.autoRotateExif,
          marginPt: marginPt,
          targetBytes: targetBytes,
          minQuality: _settings.pdfMinQuality,
          minDim: _settings.pdfMinDim,
        );
        var clean = _imgFileNameCtrl.text.trim();
        if (clean.isEmpty) clean = 'ملف_الصور';
        if (!clean.toLowerCase().endsWith('.pdf')) clean = '$clean.pdf';
        final outFile = File('${dir.path}/$clean');
        await outFile.writeAsBytes(pdfBytes);
        outFiles.add(outFile);
      }

      await _shareOutputs(outFiles, 'Images_PDFs');
      setState(() => _busy = false);
      if (outFiles.length == 1) {
        final sz = formatSize(await outFiles.first.length());
        _showSnack('تم إنشاء الملف بنجاح! الحجم: $sz');
      } else {
        _showSnack('تم إنشاء ${outFiles.length} ملف PDF بنجاح!');
      }
    } catch (e) {
      setState(() => _busy = false);
      _showSnack('خطأ أثناء الإنشاء: $e', isError: true);
    }
  }

  // تنفيذ ضغط ودمج ملفات PDF
  Future<void> _runPdfCompression() async {
    final selected = _pdfs.where((e) => e.selected).toList();
    if (selected.isEmpty) {
      _showSnack('يرجى إضافة وتحديد ملف PDF واحد على الأقل.', isError: true);
      return;
    }

    setState(() {
      _busy = true;
      _busyMsg = 'جاري ضغط ملفات PDF...';
    });

    try {
      final dir = await getTemporaryDirectory();
      final bool useTarget = (_pdfModeIndex == 0 || _pdfModeIndex == 2);
      final int targetBytes = useTarget ? (_pdfTargetMB * 1024 * 1024).round() : 0;
      final double renderDpi = useTarget
          ? 135.0
          : (_pdfModeIndex == 3
              ? 120.0
              : (_pdfModeIndex == 4 ? 150.0 : _pdfDpi.toDouble()));
      final int startQ = useTarget
          ? 75
          : (_pdfModeIndex == 3
              ? 70
              : (_pdfModeIndex == 4 ? 85 : _pdfQuality));

      final List<File> outFiles = [];

      if (_pdfMergeAll) {
        final List<Uint8List> allPagePngs = [];
        for (int i = 0; i < selected.length; i++) {
          final item = selected[i];
          setState(() {
            item.status = 'جاري القراءة...';
            _busyMsg = 'قراءة صفحات الملف ${i + 1}/${selected.length}...';
          });
          await for (final page in Printing.raster(item.bytes, dpi: renderDpi)) {
            allPagePngs.add(await page.toPng());
          }
        }
        setState(() => _busyMsg = 'جاري ضغط ودمج ${allPagePngs.length} صفحة...');
        final mergedBytes = await buildPdfWithTargetSize(
          imageBytesList: allPagePngs,
          rotations: List.filled(allPagePngs.length, 0),
          pageMode: 'ORIGINAL',
          startQuality: startQ,
          startMaxDim: 0,
          grayscale: _pdfGrayscale,
          autoRotateExif: false,
          marginPt: 0,
          targetBytes: targetBytes,
          minQuality: _settings.pdfMinQuality,
          minDim: _settings.pdfMinDim,
        );
        final outFile = File('${dir.path}/Merged${_settings.compressedSuffix}.pdf');
        await outFile.writeAsBytes(mergedBytes);
        outFiles.add(outFile);

        for (final item in selected) {
          item.newBytes = mergedBytes.length;
          item.status = 'تم الدمج ✓';
        }
      } else {
        for (int i = 0; i < selected.length; i++) {
          final item = selected[i];
          setState(() {
            item.status = 'جاري الضغط...';
            _busyMsg = 'ضغط الملف ${i + 1}/${selected.length}: ${item.name}';
          });
          final List<Uint8List> pagePngs = [];
          await for (final page in Printing.raster(item.bytes, dpi: renderDpi)) {
            pagePngs.add(await page.toPng());
          }
          final compBytes = await buildPdfWithTargetSize(
            imageBytesList: pagePngs,
            rotations: List.filled(pagePngs.length, 0),
            pageMode: 'ORIGINAL',
            startQuality: startQ,
            startMaxDim: 0,
            grayscale: _pdfGrayscale,
            autoRotateExif: false,
            marginPt: 0,
            targetBytes: targetBytes,
            minQuality: _settings.pdfMinQuality,
            minDim: _settings.pdfMinDim,
          );
          final outName = '${getBaseName(item.name)}${_settings.compressedSuffix}.pdf';
          final outFile = File('${dir.path}/$outName');
          await outFile.writeAsBytes(compBytes);
          outFiles.add(outFile);

          setState(() {
            item.newBytes = compBytes.length;
            item.status = 'تم ✓';
          });
        }
      }

      await _shareOutputs(outFiles, 'Compressed_PDFs');
      setState(() => _busy = false);
      _showSnack('تم الضغط بنجاح! يمكنك حفظ الملف أو مشاركته الآن.');
    } catch (e) {
      setState(() => _busy = false);
      _showSnack('خطأ أثناء الضغط: $e', isError: true);
    }
  }

  Future<void> _shareOutputs(List<File> files, String zipPrefix) async {
    if (files.isEmpty) return;
    if (_settings.autoZipBatchOutput && files.length > 1) {
      final archive = Archive();
      for (final f in files) {
        final b = await f.readAsBytes();
        archive.addFile(ArchiveFile(f.uri.pathSegments.last, b.length, b));
      }
      final zipData = ZipEncoder().encode(archive);
      final dir = await getTemporaryDirectory();
      final zipFile = File('${dir.path}/$zipPrefix.zip');
      await zipFile.writeAsBytes(zipData);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(zipFile.path)], title: 'ملفات PDF المضغوطة'),
      );
    } else {
      await SharePlus.instance.share(
        ShareParams(
          files: files.map((f) => XFile(f.path)).toList(),
          title: 'ملفات PDF الجاهزة',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF16325C),
        foregroundColor: Colors.white,
        title: const Text(
          'منصة الصور وملفات PDF الذكية (v3)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.amberAccent,
          tabs: const [
            Tab(icon: Icon(Icons.image), text: 'صور → PDF'),
            Tab(icon: Icon(Icons.compress), text: 'ضغط ودمج PDF'),
            Tab(icon: Icon(Icons.settings), text: 'الإعدادات'),
          ],
        ),
      ),
      body: Stack(
        children: [
          TabBarView(
            controller: _tabController,
            children: [
              _buildImagesTab(),
              _buildPdfTab(),
              _buildSettingsTab(),
            ],
          ),
          if (_busy)
            Container(
              color: Colors.black54,
              child: Center(
                child: Card(
                  margin: const EdgeInsets.all(24),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(_busyMsg, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ==========================================================
  // واجهة التبويب 1: تحويل الصور إلى PDF
  // ==========================================================
  Widget _buildImagesTab() {
    final selCount = _images.where((e) => e.selected).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF197A32), foregroundColor: Colors.white),
                onPressed: () => _pickImagesOrZip(zipOnly: false),
                icon: const Icon(Icons.add_photo_alternate, size: 18),
                label: const Text('اختيار صور (WEBP/JPG/PNG)'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB31B1B), foregroundColor: Colors.white),
                onPressed: () => _pickImagesOrZip(zipOnly: true),
                icon: const Icon(Icons.folder_zip, size: 18),
                label: const Text('استيراد ZIP'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _images.sort((a, b) => naturalSortKey(a.name).compareTo(naturalSortKey(b.name)));
                  });
                },
                icon: const Icon(Icons.sort_by_alpha, size: 18),
                label: const Text('ترتيب ذكي'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  final all = _images.every((e) => e.selected);
                  setState(() {
                    for (final item in _images) {
                      item.selected = !all;
                    }
                  });
                },
                icon: const Icon(Icons.select_all, size: 18),
                label: const Text('تحديد الكل'),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => _images.clear()),
                icon: const Icon(Icons.delete_sweep, size: 18, color: Colors.red),
                label: const Text('تفريغ', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _imgFileNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'اسم ملف PDF',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _pageMode,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'مقاس الصفحة',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'A4_AUTO', child: Text('A4 تلقائي (ذكي)')),
                          DropdownMenuItem(value: 'A4_PORTRAIT', child: Text('A4 عمودي')),
                          DropdownMenuItem(value: 'A4_LANDSCAPE', child: Text('A4 أفقي')),
                          DropdownMenuItem(value: 'LETTER_PORTRAIT', child: Text('Letter')),
                          DropdownMenuItem(value: 'ORIGINAL', child: Text('مقاس الصورة الأصلي')),
                        ],
                        onChanged: (v) => setState(() => _pageMode = v ?? 'A4_AUTO'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('الجودة: $_imgQuality%', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Expanded(
                      child: Slider(
                        value: _imgQuality.toDouble(),
                        min: 15,
                        max: 100,
                        divisions: 17,
                        onChanged: (v) => setState(() => _imgQuality = v.round()),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      label: const Text('هوامش بيضاء'),
                      selected: _imgWhiteMargin,
                      onSelected: (v) => setState(() => _imgWhiteMargin = v),
                    ),
                    FilterChip(
                      label: const Text('أبيض وأسود'),
                      selected: _imgGrayscale,
                      onSelected: (v) => setState(() => _imgGrayscale = v),
                    ),
                    FilterChip(
                      label: const Text('ملف لكل صورة'),
                      selected: _imgSeparate,
                      onSelected: (v) => setState(() => _imgSeparate = v),
                    ),
                    FilterChip(
                      label: Text('حجم أقصى ≤ ${_imgTargetMB.toStringAsFixed(2)} MB'),
                      selected: _imgUseTarget,
                      onSelected: (v) => setState(() => _imgUseTarget = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _images.isEmpty
              ? const Center(
                  child: Text(
                    'لا توجد صور بعد.\nاضغط "اختيار صور" أو "استيراد ZIP" للبدء.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                )
              : ListView.builder(
                  itemCount: _images.length,
                  itemBuilder: (ctx, i) {
                    final item = _images[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: ListTile(
                        leading: Checkbox(
                          value: item.selected,
                          onChanged: (v) => setState(() => item.selected = v ?? true),
                        ),
                        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${item.ext} • ${item.dims} • ${formatSize(item.bytes.length)} • تدوير ${item.rotation}°'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'تدوير 90°',
                              icon: const Icon(Icons.rotate_right, color: Colors.deepPurple),
                              onPressed: () => setState(() => item.rotation = (item.rotation + 90) % 360),
                            ),
                            IconButton(
                              tooltip: 'أعلى',
                              icon: const Icon(Icons.arrow_upward, size: 20),
                              onPressed: i == 0
                                  ? null
                                  : () => setState(() {
                                        final tmp = _images.removeAt(i);
                                        _images.insert(i - 1, tmp);
                                      }),
                            ),
                            IconButton(
                              tooltip: 'حذف',
                              icon: const Icon(Icons.close, color: Colors.red, size: 20),
                              onPressed: () => setState(() => _images.removeAt(i)),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          color: const Color(0xFFE8ECF1),
          child: SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF197A32), foregroundColor: Colors.white),
              onPressed: _generateImagesPdf,
              icon: const Icon(Icons.picture_as_pdf),
              label: Text(
                'إنشاء ومشاركة ملف PDF الآن ($selCount صورة محددة)',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // واجهة التبويب 2: ضغط ودمج ملفات PDF
  // ==========================================================
  Widget _buildPdfTab() {
    final selCount = _pdfs.where((e) => e.selected).length;
    final bool showTarget = (_pdfModeIndex == 0 || _pdfModeIndex == 2);
    final bool showManual = (_pdfModeIndex == 1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF197A32), foregroundColor: Colors.white),
                onPressed: () => _pickPdfsOrZip(zipOnly: false),
                icon: const Icon(Icons.picture_as_pdf, size: 18),
                label: const Text('اختيار ملفات PDF'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB31B1B), foregroundColor: Colors.white),
                onPressed: () => _pickPdfsOrZip(zipOnly: true),
                icon: const Icon(Icons.folder_zip, size: 18),
                label: const Text('استيراد ZIP (ملفات PDF)'),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => _pdfs.clear()),
                icon: const Icon(Icons.delete_sweep, size: 18, color: Colors.red),
                label: const Text('تفريغ', style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                DropdownButtonFormField<int>(
                  initialValue: _pdfModeIndex,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'وضع الضغط',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('ضغط ذكي لأقل من حجم مستهدف (MB)')),
                    DropdownMenuItem(value: 1, child: Text('تحكم يدوي (الدقة DPI + الجودة %)')),
                    DropdownMenuItem(value: 2, child: Text('قالب فائق الضغط (إيميل < 1MB)')),
                    DropdownMenuItem(value: 3, child: Text('قالب متوازن (مذاكرة ومطبوعات)')),
                    DropdownMenuItem(value: 4, child: Text('قالب جودة عالية (أرشفة)')),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _pdfModeIndex = v ?? 0;
                      if (_pdfModeIndex == 2) _pdfTargetMB = 0.95;
                    });
                  },
                ),
                if (showTarget) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('الحجم المستهدف: ${_pdfTargetMB.toStringAsFixed(2)} MB',
                          style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFC2410C))),
                      Expanded(
                        child: Slider(
                          value: _pdfTargetMB.clamp(0.2, 10.0),
                          min: 0.2,
                          max: 10.0,
                          divisions: 98,
                          onChanged: (v) => setState(() => _pdfTargetMB = v),
                        ),
                      ),
                    ],
                  ),
                ],
                if (showManual) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _pdfDpi,
                          isDense: true,
                          decoration: const InputDecoration(labelText: 'الدقة DPI', border: OutlineInputBorder()),
                          items: const [72, 96, 120, 150, 200]
                              .map((d) => DropdownMenuItem(value: d, child: Text('$d DPI')))
                              .toList(),
                          onChanged: (v) => setState(() => _pdfDpi = v ?? 120),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          children: [
                            Text('الجودة: $_pdfQuality%'),
                            Slider(
                              value: _pdfQuality.toDouble(),
                              min: 15,
                              max: 100,
                              onChanged: (v) => setState(() => _pdfQuality = v.round()),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('تدرج رمادي (حجم أصغر)'),
                      selected: _pdfGrayscale,
                      onSelected: (v) => setState(() => _pdfGrayscale = v),
                    ),
                    FilterChip(
                      label: const Text('دمج الكل في PDF واحد'),
                      selected: _pdfMergeAll,
                      onSelected: (v) => setState(() => _pdfMergeAll = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _pdfs.isEmpty
              ? const Center(
                  child: Text(
                    'لا توجد ملفات PDF بعد.\nاضغط "اختيار ملفات PDF" أو "استيراد ZIP".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                )
              : ListView.builder(
                  itemCount: _pdfs.length,
                  itemBuilder: (ctx, i) {
                    final item = _pdfs[i];
                    String saveInfo = '';
                    if (item.newBytes != null && item.origBytes > 0) {
                      final pct = ((1.0 - (item.newBytes! / item.origBytes)) * 100).toStringAsFixed(1);
                      saveInfo = ' → ${formatSize(item.newBytes!)} (توفير $pct%)';
                    }
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      child: ListTile(
                        leading: Checkbox(
                          value: item.selected,
                          onChanged: (v) => setState(() => item.selected = v ?? true),
                        ),
                        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('الأصلي: ${formatSize(item.origBytes)}$saveInfo • ${item.status}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.close, color: Colors.red),
                          onPressed: () => setState(() => _pdfs.removeAt(i)),
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          color: const Color(0xFFE8ECF1),
          child: SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFC2410C), foregroundColor: Colors.white),
              onPressed: _runPdfCompression,
              icon: const Icon(Icons.compress),
              label: Text(
                'بدء ضغط ملفات PDF الآن ($selCount ملف محدد)',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // واجهة التبويب 3: الإعدادات المتقدمة
  // ==========================================================
  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('1. إعدادات الصور والهوامش', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Divider(),
                Text('الجودة الافتراضية للصور: ${_settings.defaultImgQuality}%'),
                Slider(
                  value: _settings.defaultImgQuality.toDouble(),
                  min: 20,
                  max: 100,
                  divisions: 16,
                  onChanged: (v) => setState(() => _settings.defaultImgQuality = v.round()),
                ),
                Text('حجم الهامش الأبيض: ${_settings.defaultMarginPt.round()} pt'),
                Slider(
                  value: _settings.defaultMarginPt,
                  min: 0,
                  max: 60,
                  divisions: 12,
                  onChanged: (v) => setState(() => _settings.defaultMarginPt = v),
                ),
                Text('أقصى أبعاد للصورة: ${_settings.imgMaxDim} px'),
                Slider(
                  value: _settings.imgMaxDim.toDouble().clamp(800, 4000),
                  min: 800,
                  max: 4000,
                  divisions: 16,
                  onChanged: (v) => setState(() => _settings.imgMaxDim = v.round()),
                ),
                SwitchListTile(
                  title: const Text('تصحيح اتجاه صور الموبايل تلقائياً (EXIF)'),
                  value: _settings.autoRotateExif,
                  onChanged: (v) => setState(() => _settings.autoRotateExif = v),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('2. إعدادات ضغط PDF الذكي وملفات ZIP', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Divider(),
                Text('الحجم المستهدف الافتراضي: ${_settings.pdfTargetMB.toStringAsFixed(2)} MB'),
                Slider(
                  value: _settings.pdfTargetMB.clamp(0.2, 10.0),
                  min: 0.2,
                  max: 10.0,
                  divisions: 98,
                  onChanged: (v) => setState(() => _settings.pdfTargetMB = v),
                ),
                Text('أقل جودة مسموحة في الضغط الذكي: ${_settings.pdfMinQuality}%'),
                Slider(
                  value: _settings.pdfMinQuality.toDouble(),
                  min: 15,
                  max: 75,
                  divisions: 12,
                  onChanged: (v) => setState(() => _settings.pdfMinQuality = v.round()),
                ),
                SwitchListTile(
                  title: const Text('تجاهل النسخ المكررة مثل file (1).jpg'),
                  value: _settings.skipDuplicateCopies,
                  onChanged: (v) => setState(() => _settings.skipDuplicateCopies = v),
                ),
                SwitchListTile(
                  title: const Text('تجميع الملفات الناتجة تلقائياً في ملف ZIP واحد'),
                  value: _settings.autoZipBatchOutput,
                  onChanged: (v) => setState(() => _settings.autoZipBatchOutput = v),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF197A32), foregroundColor: Colors.white, padding: const EdgeInsets.all(14)),
                onPressed: () async {
                  await _settings.save();
                  setState(() {
                    _imgQuality = _settings.defaultImgQuality;
                    _pdfTargetMB = _settings.pdfTargetMB;
                  });
                  _showSnack('تم حفظ جميع الإعدادات بنجاح!');
                },
                icon: const Icon(Icons.save),
                label: const Text('حفظ الإعدادات'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.red, padding: const EdgeInsets.all(14)),
                onPressed: () async {
                  await _settings.reset();
                  setState(() {
                    _imgQuality = _settings.defaultImgQuality;
                    _pdfTargetMB = _settings.pdfTargetMB;
                  });
                  _showSnack('تمت استعادة الإعدادات الافتراضية.');
                },
                icon: const Icon(Icons.restore),
                label: const Text('استعادة الافتراضي'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
