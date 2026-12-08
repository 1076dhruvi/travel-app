import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import '../models/document.dart';
import '../services/database_service.dart';
import '../services/encryption_service.dart';
import '../theme/app_theme.dart';

// 🔐 DOCUMENTS VAULT SCREEN (COASTAL BLUE REDESIGN)

class DocumentsVault extends StatefulWidget {
  final int tripId;
  final String tripTitle;

  const DocumentsVault({
    super.key,
    required this.tripId,
    required this.tripTitle,
  });

  @override
  State<DocumentsVault> createState() => _DocumentsVaultState();
}

class _DocumentsVaultState extends State<DocumentsVault> {
  List<TravelDocument> _documents = [];
  bool _isLoading = false;
  final EncryptionService _encryption = EncryptionService();
  final DatabaseService _db = DatabaseService();

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    setState(() => _isLoading = true);
    final docs = await _db.getDocuments(widget.tripId);
    setState(() {
      _documents = docs;
      _isLoading = false;
    });
  }

  Future<void> _pickAndUploadDocument() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
        allowMultiple: false,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;

      setState(() => _isLoading = true);

      Uint8List? bytes = file.bytes;

      if (bytes == null && file.path != null) {
        bytes = await File(file.path!).readAsBytes();
      }

      if (bytes == null) {
        throw "File data not found";
      }

      final ext = file.extension ?? 'file';
      final fileType = (ext == 'pdf') ? 'pdf' : 'image';

      final encryptedPath = await _encryption.encryptAndSaveBytes(
        bytes,
        file.name,
        widget.tripId.toString(),
      );

      final doc = TravelDocument(
        tripId: widget.tripId,
        fileName: file.name,
        fileType: fileType,
        encryptedFilePath: encryptedPath,
        originalName: file.name,
        uploadedAt: DateTime.now(),
      );

      await _db.insertDocument(doc);
      await _loadDocuments();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Document encrypted and stored securely"),
            backgroundColor: Color(0xFF0F766E),
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Upload failed: $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _viewDocument(TravelDocument doc) async {
    try {
      setState(() => _isLoading = true);

      final tempPath = await _encryption.decryptToTempFile(
        doc.encryptedFilePath,
        doc.originalName,
      );

      setState(() => _isLoading = false);

      if (!mounted) return;

      if (doc.fileType == 'pdf') {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PdfViewerScreen(filePath: tempPath),
          ),
        );
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                ImageViewerScreen(filePath: tempPath, title: doc.originalName),
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Could not open: $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _deleteDocument(TravelDocument doc) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Document"),
        content: Text(
          "Permanently delete '${doc.originalName}'? This action cannot be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Delete", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    final file = File(doc.encryptedFilePath);
    if (await file.exists()) await file.delete();

    await _db.deleteDocument(doc.id!);
    await _loadDocuments();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Document removed from vault")),
      );
    }
  }

  IconData _getDocIcon(String fileType) =>
      fileType == 'pdf' ? Icons.picture_as_pdf_rounded : Icons.image_rounded;

  Color _getDocColor(String fileType) =>
      fileType == 'pdf' ? const Color(0xFFDC2626) : AppTheme.coastalBlue;

  String _formatDate(DateTime dt) =>
      "${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceBlueGrey,
      appBar: AppBar(
        backgroundColor: AppTheme.coastalNavyDark,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Documents Vault",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text(
              widget.tripTitle,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle_outline_rounded, size: 24),
            tooltip: "Upload Document",
            onPressed: _pickAndUploadDocument,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.coastalBlue),
            )
          : Column(
              children: [
                // Vault Encryption Status Header
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      bottom: BorderSide(color: AppTheme.borderBlueGrey),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0F766E,
                          ).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.verified_user_rounded,
                          color: Color(0xFF0F766E),
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "AES-256 Encrypted Offline Vault",
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textSlatePrimary,
                              ),
                            ),
                            SizedBox(height: 1),
                            Text(
                              "Passports, tickets, and IDs stored safely on this device",
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSlateSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Documents List or Empty State
                Expanded(
                  child: _documents.isEmpty
                      ? _buildEmptyState()
                      : _buildDocumentList(),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _pickAndUploadDocument,
        backgroundColor: AppTheme.coastalBlue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.upload_file_rounded, size: 20),
        label: const Text(
          "Upload Document",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: const BoxDecoration(
                color: AppTheme.coastalBlueLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.lock_outline_rounded,
                size: 52,
                color: AppTheme.coastalBlue,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              "No Documents Yet",
              style: TextStyle(
                color: AppTheme.textSlatePrimary,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              "Securely store your passports, boarding passes, hotel bookings, and travel insurance offline.",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSlateSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.coastalBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 13,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _pickAndUploadDocument,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text(
                "Upload First Document",
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentList() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 85),
      itemCount: _documents.length,
      itemBuilder: (context, index) {
        final doc = _documents[index];
        final docColor = _getDocColor(doc.fileType);

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.borderBlueGrey),
            boxShadow: const [
              BoxShadow(
                color: Color(0x060F172A),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: docColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(_getDocIcon(doc.fileType), color: docColor, size: 24),
            ),
            title: Text(
              doc.originalName,
              style: const TextStyle(
                color: AppTheme.textSlatePrimary,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_rounded,
                          size: 10,
                          color: Color(0xFF0F766E),
                        ),
                        SizedBox(width: 3),
                        Text(
                          "Encrypted",
                          style: TextStyle(
                            color: Color(0xFF0F766E),
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatDate(doc.uploadedAt),
                    style: const TextStyle(
                      color: AppTheme.textCoastalMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.visibility_outlined,
                    color: AppTheme.coastalBlue,
                    size: 22,
                  ),
                  tooltip: "View Document",
                  onPressed: () => _viewDocument(doc),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                    size: 22,
                  ),
                  tooltip: "Delete Document",
                  onPressed: () => _deleteDocument(doc),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// 📄 PDF VIEWER SCREEN

class PdfViewerScreen extends StatefulWidget {
  final String filePath;

  const PdfViewerScreen({super.key, required this.filePath});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  int _totalPages = 0;
  int _currentPage = 0;
  bool _isReady = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: AppTheme.coastalNavyDark,
        title: Text(
          _isReady
              ? "Page $_currentPage / $_totalPages"
              : "Loading Document...",
          style: const TextStyle(fontSize: 16),
        ),
      ),
      body: PDFView(
        filePath: widget.filePath,
        enableSwipe: true,
        swipeHorizontal: true,
        autoSpacing: true,
        pageFling: true,
        onRender: (pages) {
          setState(() {
            _totalPages = pages ?? 0;
            _currentPage = 1;
            _isReady = true;
          });
        },
        onPageChanged: (page, total) {
          setState(() => _currentPage = (page ?? 0) + 1);
        },
        onError: (error) => debugPrint("PDF Error: $error"),
      ),
    );
  }
}

// 🖼️ IMAGE VIEWER SCREEN

class ImageViewerScreen extends StatelessWidget {
  final String filePath;
  final String title;

  const ImageViewerScreen({
    super.key,
    required this.filePath,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: AppTheme.coastalNavyDark,
        title: Text(
          title,
          style: const TextStyle(fontSize: 14),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Center(
        child: InteractiveViewer(
          panEnabled: true,
          minScale: 0.5,
          maxScale: 4.0,
          child: Image.file(
            File(filePath),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.broken_image_rounded,
                  color: Colors.white54,
                  size: 70,
                ),
                SizedBox(height: 12),
                Text(
                  "Could not load image",
                  style: TextStyle(color: Colors.white54),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
