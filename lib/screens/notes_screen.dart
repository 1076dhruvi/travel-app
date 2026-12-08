import 'package:flutter/material.dart';
import '../models/note.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/note_item.dart';

class NotesScreen extends StatefulWidget {
  final int tripId;

  const NotesScreen({super.key, required this.tripId});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final DatabaseService _databaseService = DatabaseService();

  List<Note> notes = [];

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final result = await _databaseService.getNotesByTrip(widget.tripId);
    setState(() {
      notes = result;
    });
  }

  String _getTimestamp() {
    final now = DateTime.now();
    return "${now.day.toString().padLeft(2, '0')}/"
        "${now.month.toString().padLeft(2, '0')}/"
        "${now.year} "
        "${now.hour.toString().padLeft(2, '0')}:"
        "${now.minute.toString().padLeft(2, '0')}";
  }

  Future<void> _showNoteDialog({Note? note}) async {
    final titleController = TextEditingController(text: note?.title ?? '');
    final contentController = TextEditingController(text: note?.content ?? '');

    int selectedColor = note?.color ?? const Color(0xFF0284C7).toARGB32();
    bool reminderEnabled = note?.reminderTime != null;
    DateTime? reminderDateTime;

    if (note?.reminderTime != null) {
      reminderDateTime = DateTime.tryParse(note!.reminderTime!);
    }

    final List<Color> paletteColors = [
      const Color(0xFF0284C7), // Coastal Blue
      const Color(0xFF0F766E), // Sea Teal
      const Color(0xFF1D4ED8), // Cobalt
      const Color(0xFFD97706), // Amber Sand
      const Color(0xFFE11D48), // Rose Coral
    ];

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Text(
                note == null ? "Add Travel Note" : "Edit Note",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: "Title",
                        hintText: "e.g. Flight booking reference",
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: contentController,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: "Note details",
                        hintText: "Write your travel thoughts or notes here...",
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      "Color Tag",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textSlateSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: paletteColors.map((color) {
                        final isSel = selectedColor == color.toARGB32();
                        return GestureDetector(
                          onTap: () {
                            setDialogState(() {
                              selectedColor = color.toARGB32();
                            });
                          },
                          child: Container(
                            margin: const EdgeInsets.only(right: 10),
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSel
                                    ? Colors.black87
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x140F172A),
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                            child: isSel
                                ? const Icon(
                                    Icons.check,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: AppTheme.coastalBlue,
                      activeTrackColor: AppTheme.coastalBlueLight,
                      title: const Text(
                        "Set Travel Reminder",
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      value: reminderEnabled,
                      onChanged: (value) {
                        setDialogState(() {
                          reminderEnabled = value;
                          if (!value) {
                            reminderDateTime = null;
                          }
                        });
                      },
                    ),
                    if (reminderEnabled) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceBlueGrey,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.borderBlueGrey),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.calendar_today_rounded,
                                color: AppTheme.coastalBlue,
                                size: 18,
                              ),
                              title: Text(
                                reminderDateTime == null
                                    ? "Select date"
                                    : "${reminderDateTime!.day.toString().padLeft(2, '0')}/${reminderDateTime!.month.toString().padLeft(2, '0')}/${reminderDateTime!.year}",
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              onTap: () async {
                                final selectedDate = await showDatePicker(
                                  context: context,
                                  initialDate:
                                      reminderDateTime ?? DateTime.now(),
                                  firstDate: DateTime.now(),
                                  lastDate: DateTime(2100),
                                );

                                if (selectedDate != null) {
                                  setDialogState(() {
                                    reminderDateTime = DateTime(
                                      selectedDate.year,
                                      selectedDate.month,
                                      selectedDate.day,
                                      reminderDateTime?.hour ?? 9,
                                      reminderDateTime?.minute ?? 0,
                                    );
                                  });
                                }
                              },
                            ),
                            const Divider(height: 1),
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.access_time_rounded,
                                color: AppTheme.coastalBlue,
                                size: 18,
                              ),
                              title: Text(
                                reminderDateTime == null
                                    ? "Select time"
                                    : "${reminderDateTime!.hour.toString().padLeft(2, '0')}:${reminderDateTime!.minute.toString().padLeft(2, '0')}",
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              onTap: () async {
                                final selectedTime = await showTimePicker(
                                  context: context,
                                  initialTime: reminderDateTime == null
                                      ? TimeOfDay.now()
                                      : TimeOfDay(
                                          hour: reminderDateTime!.hour,
                                          minute: reminderDateTime!.minute,
                                        ),
                                );

                                if (selectedTime != null) {
                                  setDialogState(() {
                                    final baseDate =
                                        reminderDateTime ?? DateTime.now();
                                    reminderDateTime = DateTime(
                                      baseDate.year,
                                      baseDate.month,
                                      baseDate.day,
                                      selectedTime.hour,
                                      selectedTime.minute,
                                    );
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Cancel"),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.coastalBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () async {
                    if (titleController.text.trim().isEmpty ||
                        contentController.text.trim().isEmpty) {
                      return;
                    }

                    if (reminderEnabled && reminderDateTime == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Please select reminder date and time"),
                        ),
                      );
                      return;
                    }

                    if (note == null) {
                      final newNote = Note(
                        tripId: widget.tripId,
                        title: titleController.text.trim(),
                        content: contentController.text.trim(),
                        timestamp: _getTimestamp(),
                        color: selectedColor,
                        reminderTime: reminderDateTime?.toIso8601String(),
                      );

                      final id = await _databaseService.insertNote(newNote);

                      if (reminderDateTime != null) {
                        await NotificationService.scheduleNoteReminder(
                          id: id,
                          title: newNote.title,
                          content: newNote.content,
                          reminderTime: reminderDateTime!,
                        );
                      }
                    } else {
                      await NotificationService.cancelNoteReminder(note.id!);

                      final updatedNote = Note(
                        id: note.id,
                        tripId: note.tripId,
                        title: titleController.text.trim(),
                        content: contentController.text.trim(),
                        timestamp: _getTimestamp(),
                        color: selectedColor,
                        isPinned: note.isPinned,
                        reminderTime: reminderDateTime?.toIso8601String(),
                      );

                      await _databaseService.updateNote(updatedNote);

                      if (reminderDateTime != null) {
                        await NotificationService.scheduleNoteReminder(
                          id: note.id!,
                          title: updatedNote.title,
                          content: updatedNote.content,
                          reminderTime: reminderDateTime!,
                        );
                      }
                    }

                    if (context.mounted) {
                      Navigator.pop(context);
                    }

                    _loadNotes();
                  },
                  child: Text(note == null ? "Add Note" : "Save Changes"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _deleteNote(Note note) async {
    await NotificationService.cancelNoteReminder(note.id!);
    await _databaseService.deleteNote(note.id!);
    _loadNotes();
  }

  Future<void> _togglePin(Note note) async {
    await _databaseService.toggleNotePin(note);
    _loadNotes();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.surfaceBlueGrey,
      appBar: AppBar(
        backgroundColor: AppTheme.coastalNavyDark,
        title: const Text(
          "Trip Notes & Reminders",
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: notes.isEmpty
          ? Center(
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
                        Icons.edit_note_rounded,
                        size: 52,
                        color: AppTheme.coastalBlue,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      "No Travel Notes Yet",
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textSlatePrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      "Jot down flight details, hotel codes, local restaurant ideas, or set scheduled reminders.",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSlateSecondary,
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
                      onPressed: () => _showNoteDialog(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text(
                        "Add First Note",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 85),
              itemCount: notes.length,
              itemBuilder: (context, index) {
                final note = notes[index];
                return NoteItem(
                  note: note,
                  onEdit: () => _showNoteDialog(note: note),
                  onDelete: () => _deleteNote(note),
                  onPin: () => _togglePin(note),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNoteDialog(),
        backgroundColor: AppTheme.coastalBlue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded, size: 20),
        label: const Text(
          "Add Note",
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
