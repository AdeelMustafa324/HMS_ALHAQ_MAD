import 'dart:convert';
import 'dart:typed_data';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_result.dart';
import '../supabase_client.dart';
import 'schema_repository.dart';
import 'draft_store.dart';
import '../supabase_config.dart';

class DocumentRepository {
  DocumentRepository(
    this.gateway, {
    this.storeFile,
    this.owner,
    this.store = const SecureDraftStore(),
  });
  final String? owner;
  final DraftStore store;
  bool canRecover = false;
  String _key(String visit, String? report) => draftKey(
    SupabaseConfig.url,
    owner!,
    'common',
    'attach_document',
    '$visit/${report ?? "visit"}',
  );
  String? get pendingType => _pending?['document_type'] as String?;
  String? get pendingOrder => _pending?['order_item_id'] as String?;

  // Never cache file contents, signed URLs or credentials.
  Future<void> restoreAttachment(
    String visit, {
    String? report,
    String? order,
  }) async {
    if (owner == null || awaitingConfirmation) return;
    try {
      final encoded = await store.read(_key(visit, report));
      if (encoded == null) return;
      final data = jsonDecode(encoded);
      if (data is! Map<String, dynamic> ||
          data['encounter_id'] != visit ||
          data['lab_result_id'] != report ||
          (report != null && data['order_item_id'] != order) ||
          !const [
            'consent',
            'referral',
            'discharge_summary',
            'lab_report',
            'other',
          ].contains(data['document_type'])) {
        return;
      }
      final request = data['request_id'];
      if (request is! String || !RegExp(r'^[0-9a-f]{32}$').hasMatch(request)) {
        return;
      }
      final prefix = data['document_type'] == 'lab_report'
          ? '$visit/lab/${data['order_item_id']}/'
          : '$visit/';
      if (![
        'pdf',
        'jpg',
        'jpeg',
        'png',
      ].any((ext) => data['file_path'] == '$prefix$request.$ext')) {
        return;
      }
      _pending = Map.unmodifiable(data);
      canRecover = true;
    } catch (_) {
      // A storage error must not be interpreted as a successful confirmation.
      canRecover = false;
    }
  }

  final DataGateway gateway;
  final Future<void> Function(String, Uint8List, String)? storeFile;
  Map<String, dynamic>? _pending;
  bool get awaitingConfirmation => _pending != null;

  Future<AppResult<void>> retryAttachment() async {
    final payload = _pending;
    if (payload == null) {
      return const AppFailure('No upload is awaiting confirmation.');
    }
    try {
      final result = await gateway.command(
        'common',
        'attach_document',
        payload,
      );
      if (result is AppSuccess<void>) {
        _pending = null;
        if (owner != null && canRecover) {
          try {
            await store.delete(
              _key(payload['encounter_id'], payload['lab_result_id']),
            );
          } catch (_) {
            // Replaying the same confirmation is idempotent on the server.
          }
        }
        canRecover = false;
        return result;
      }
    } on Exception {
      // A lost response can follow a commit. Reuse the exact request and path.
    }
    return const AppFailure(
      'File uploaded. Retry confirmation here without uploading again. If this continues, contact your administrator.',
    );
  }

  Future<AppResult<void>> upload(
    String encounterId,
    String type,
    String filename,
    Uint8List bytes, {
    String? orderItemId,
    String? labResultId,
  }) async {
    if (awaitingConfirmation) {
      return const AppFailure('Confirm the previous upload first.');
    }
    if (!gateway.connected) {
      return const AppFailure('Connect the new database before uploading.');
    }
    if (!const [
          'consent',
          'referral',
          'discharge_summary',
          'lab_report',
          'other',
        ].contains(type) ||
        (type != 'lab_report' &&
            (labResultId != null || orderItemId != null))) {
      return const AppFailure(
        'Choose a valid document type and matching order.',
      );
    }
    final suffix = filename.split('.').last.toLowerCase();
    if (bytes.isEmpty ||
        !filename.contains('.') ||
        !['pdf', 'jpg', 'jpeg', 'png'].contains(suffix) ||
        bytes.length > 10 * 1024 * 1024) {
      return const AppFailure('Choose a PDF, JPG or PNG file up to 10 MB.');
    }
    if (type == 'lab_report' && (orderItemId == null || orderItemId.isEmpty)) {
      return const AppFailure('Choose the laboratory order for this report.');
    }
    final signature = switch (suffix) {
      'pdf' => const [0x25, 0x50, 0x44, 0x46, 0x2d],
      'png' => const [137, 80, 78, 71, 13, 10, 26, 10],
      _ => const [0xff, 0xd8, 0xff],
    };
    if (bytes.length <= signature.length ||
        signature.asMap().entries.any(
          (entry) => bytes[entry.key] != entry.value,
        )) {
      return const AppFailure(
        'File contents do not match the selected file type.',
      );
    }
    final random = Random.secure();
    final key = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final path = type == 'lab_report'
        ? '$encounterId/lab/$orderItemId/$key.$suffix'
        : '$encounterId/$key.$suffix';
    try {
      final mime = suffix == 'pdf'
          ? 'application/pdf'
          : suffix == 'png'
          ? 'image/png'
          : 'image/jpeg';
      if (storeFile != null) {
        await storeFile!(path, bytes, mime);
      } else {
        await supabaseClient.storage
            .from('patient-documents')
            .uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: mime),
            );
      }
      _pending = Map.unmodifiable({
        'request_id': key,
        'encounter_id': encounterId,
        'document_type': type,
        'order_item_id': ?orderItemId,
        'lab_result_id': ?labResultId,
        'file_path': path,
      });
      if (owner != null) {
        try {
          await store.write(
            _key(encounterId, labResultId),
            jsonEncode(_pending),
          );
          canRecover = true;
        } catch (_) {
          canRecover = false;
        }
      }
      return await retryAttachment();
    } on Exception catch (error) {
      return AppFailure(
        'The upload could not be completed. Check your connection and retry.',
        cause: error,
      );
    }
  }

  Future<AppResult<String>> signedUrl(HmsRecord document) async {
    try {
      // Recheck row access and resolve the file on every open, including retries.
      final response = await gateway.list(
        'common',
        'patient_documents',
        filters: {
          'id': document.id,
          'encounter_id': document.text('encounter_id'),
        },
      );
      if (response is! AppSuccess<List<HmsRecord>> ||
          response.data.length != 1 ||
          response.data.single.id != document.id ||
          response.data.single.text('encounter_id') !=
              document.text('encounter_id') ||
          response.data.single.text('lab_result_id') !=
              document.text('lab_result_id') ||
          response.data.single.text('order_item_id') !=
              document.text('order_item_id') ||
          response.data.single.text('file_path').isEmpty) {
        return const AppFailure(
          'This document is unavailable. Check your access and retry.',
        );
      }
      return AppSuccess(
        await supabaseClient.storage
            .from('patient-documents')
            .createSignedUrl(response.data.single.text('file_path'), 60),
      );
    } on Exception catch (error) {
      return AppFailure(
        'Unable to open this document. Check your access and retry.',
        cause: error,
      );
    }
  }
}
