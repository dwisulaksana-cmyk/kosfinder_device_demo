import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../cloud_config.dart';
import '../services/device_location_service.dart';
import '../services/draft_repository.dart';
import '../services/photo_upload_service.dart';
import 'sensor_demo_page.dart';

class DeviceDemoPage extends StatefulWidget {
  const DeviceDemoPage({super.key});

  @override
  State<DeviceDemoPage> createState() => _DeviceDemoPageState();
}

class _DeviceDemoPageState extends State<DeviceDemoPage> {
  final TextEditingController _nameController = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  final DraftRepository _drafts = DraftRepository();
  final DeviceLocationService _location = DeviceLocationService();
  final PhotoUploadService _uploader = PhotoUploadService();

  String? _photoPath;
  String? _storagePath;
  String? _publicUrl;
  double? _latitude;
  double? _longitude;
  LocationFailureType? _locationError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreLocalDraft());
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _notice(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _restoreLocalDraft() async {
    try {
      final draft = await _drafts.load();
      if (mounted) {
        final name = draft['name'];
        final photoPath = draft['photoPath'];
        final latitude = draft['latitude'];
        final longitude = draft['longitude'];
        final storagePath = draft['storagePath'];
        final publicUrl = draft['publicUrl'];
        setState(() {
          _nameController.text = name is String ? name : '';
          _photoPath = photoPath is String ? photoPath : null;
          _latitude = latitude is num ? latitude.toDouble() : null;
          _longitude = longitude is num ? longitude.toDouble() : null;
          _storagePath = storagePath is String ? storagePath : null;
          _publicUrl = publicUrl is String ? publicUrl : null;
        });
      }
    } catch (error) {
      _notice('Draft lokal gagal dimuat: $error');
    }

    await _recoverInterruptedPicker();
  }

  Future<void> _recoverInterruptedPicker() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    try {
      final response = await _picker.retrieveLostData();
      if (response.exception != null) {
        _notice(
          'Foto yang terpilih gagal dipulihkan: '
          '${response.exception!.message ?? response.exception}',
        );
        return;
      }

      final files = response.files;
      if (files != null && files.isNotEmpty) {
        await _acceptPhoto(files.first);
      }
    } catch (error) {
      _notice('Foto yang terpilih gagal dipulihkan: $error');
    }
  }

  Future<void> _saveDraft({bool showMessage = true}) async {
    try {
      await _drafts.save({
        'name': _nameController.text.trim(),
        'photoPath': _photoPath,
        'latitude': _latitude,
        'longitude': _longitude,
        'storagePath': _storagePath,
        'publicUrl': _publicUrl,
      });
      if (showMessage) {
        _notice('Draft berhasil disimpan secara lokal.');
      }
    } catch (error) {
      _notice('Draft gagal disimpan: $error');
    }
  }

  Future<void> _acceptPhoto(XFile picked) async {
    final savedPath = await _drafts.savePermanentPhoto(picked);
    if (!mounted) {
      return;
    }

    setState(() {
      _photoPath = savedPath;
      _storagePath = null;
      _publicUrl = null;
    });
    await _saveDraft(showMessage: false);
    _notice('Foto disimpan di perangkat.');
  }

  Future<void> _choosePhoto(ImageSource source) async {
    if (_busy) {
      return;
    }

    setState(() => _busy = true);
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 80,
      );
      if (picked == null) {
        return;
      }

      await _acceptPhoto(picked);
    } on PlatformException catch (error) {
      _notice('Tidak dapat memilih foto: ${error.message ?? error.code}');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Terjadi kesalahan saat memilih foto: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _getLocation() async {
    if (_busy) {
      return;
    }

    setState(() {
      _busy = true;
      _locationError = null;
    });
    try {
      final position = await _location.getPosition();
      if (!mounted) {
        return;
      }

      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
      });
      await _saveDraft(showMessage: false);
    } on LocationFailure catch (error) {
      if (mounted) {
        setState(() => _locationError = error.type);
      }
      _notice(error.message);
    } on TimeoutException {
      _notice('Pengambilan lokasi melebihi batas waktu. Coba lagi.');
    } catch (error) {
      _notice('Gagal mengambil lokasi: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _upload() async {
    if (!CloudConfig.enabled || _busy) {
      return;
    }

    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _notice('Masukkan nama kos terlebih dahulu.');
      return;
    }

    final path = _photoPath;
    if (path == null) {
      _notice('Pilih foto yang tersedia di perangkat terlebih dahulu.');
      return;
    }

    setState(() => _busy = true);
    try {
      if (!await File(path).exists()) {
        _notice('Pilih foto yang tersedia di perangkat terlebih dahulu.');
        return;
      }

      final result = await _uploader.upload(File(path));
      if (!mounted) {
        return;
      }

      setState(() {
        _storagePath = result.storagePath;
        _publicUrl = result.publicUrl;
      });
      await _saveDraft(showMessage: false);
      _notice('Foto berhasil diunggah ke Supabase.');
    } on AuthException catch (error) {
      _notice('Autentikasi Supabase gagal: ${error.message}');
    } on StorageException catch (error) {
      _notice('Upload ke Supabase gagal: ${error.message}');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error) {
      _notice('Terjadi kesalahan saat mengunggah foto: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (error) {
      _notice('Settings lokasi tidak dapat dibuka: $error');
    }
  }

  Future<void> _openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (error) {
      _notice('Settings aplikasi tidak dapat dibuka: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('KosFinder · Device Demo'),
        actions: [
          IconButton(
            tooltip: 'Demo Accelerometer',
            icon: const Icon(Icons.sensors),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => const SensorDemoPage(),
                ),
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            CloudConfig.enabled
                ? 'Mode: Lokal + Supabase'
                : 'Mode: Lokal/offline',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: 'Nama kos',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _choosePhoto(ImageSource.camera),
                icon: const Icon(Icons.camera_alt),
                label: const Text('Kamera'),
              ),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _choosePhoto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library),
                label: const Text('Galeri'),
              ),
            ],
          ),
          if (_photoPath case final path?) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(path),
                height: 220,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const SizedBox(
                  height: 120,
                  child: Center(child: Text('File foto tidak ditemukan.')),
                ),
              ),
            ),
          ],
          const Divider(height: 32),
          FilledButton.icon(
            onPressed: _busy ? null : _getLocation,
            icon: const Icon(Icons.my_location),
            label: const Text('Ambil Koordinat GPS'),
          ),
          const SizedBox(height: 8),
          Text(
            _latitude != null && _longitude != null
                ? 'Koordinat: ${_latitude!.toStringAsFixed(6)}, '
                      '${_longitude!.toStringAsFixed(6)}'
                : 'Koordinat belum diambil.',
          ),
          if (_locationError == LocationFailureType.serviceDisabled)
            TextButton.icon(
              onPressed: _openLocationSettings,
              icon: const Icon(Icons.settings),
              label: const Text('Buka Settings Lokasi'),
            ),
          if (_locationError == LocationFailureType.deniedForever)
            TextButton.icon(
              onPressed: _openAppSettings,
              icon: const Icon(Icons.settings),
              label: const Text('Buka Settings Aplikasi'),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _saveDraft(),
            icon: const Icon(Icons.save),
            label: const Text('Simpan Draft Lokal'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy || !CloudConfig.enabled ? null : _upload,
            icon: const Icon(Icons.cloud_upload),
            label: const Text('Upload Foto ke Supabase'),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          if (_storagePath != null) ...[
            const SizedBox(height: 16),
            const Text('Storage path:'),
            SelectableText(_storagePath!),
          ],
          if (_publicUrl != null) ...[
            const SizedBox(height: 8),
            const Text('Public URL:'),
            SelectableText(_publicUrl!),
          ],
          const SizedBox(height: 20),
          const Text(
            'Privasi: koordinat GPS disimpan di draft lokal perangkat dan '
            'tidak dikirim saat upload foto.',
          ),
        ],
      ),
    );
  }
}
