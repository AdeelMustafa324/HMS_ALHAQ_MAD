import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WardSetupForm extends StatefulWidget {
  const WardSetupForm({super.key});

  @override
  State<WardSetupForm> createState() => _WardSetupFormState();
}

class _WardSetupFormState extends State<WardSetupForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _generalBedCount = TextEditingController(text: '1');
  final _generalBedFee = TextEditingController(text: '0');
  final List<_RoomDraft> _rooms = [_RoomDraft(1)];
  String _wardType = 'General';
  String _status = 'active';
  String? _formError;
  bool _isSaving = false;

  @override
  void dispose() {
    _name.dispose();
    _generalBedCount.dispose();
    _generalBedFee.dispose();
    for (final room in _rooms) {
      room.dispose();
    }
    super.dispose();
  }

  void _setRoomCount(int count) {
    setState(() {
      while (_rooms.length < count) {
        _rooms.add(_RoomDraft(_rooms.length + 1));
      }
      while (_rooms.length > count) {
        _rooms.removeLast().dispose();
      }
      _formError = null;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add ward and capacity'),
    content: SizedBox(
      width: 500,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Ward name'),
                validator: _required,
              ),
              DropdownButtonFormField<String>(
                initialValue: _wardType,
                decoration: const InputDecoration(labelText: 'Ward type'),
                items: const [
                  DropdownMenuItem(
                    value: 'General',
                    child: Text('General (beds in ward)'),
                  ),
                  DropdownMenuItem(
                    value: 'Room Ward',
                    child: Text('Room Ward (rooms with beds)'),
                  ),
                ],
                onChanged: _isSaving
                    ? null
                    : (value) => setState(() {
                        _wardType = value ?? 'General';
                        _formError = null;
                      }),
              ),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status'),
                items: const [
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                  DropdownMenuItem(
                    value: 'maintenance',
                    child: Text('Maintenance'),
                  ),
                ],
                onChanged: _isSaving
                    ? null
                    : (value) => setState(() => _status = value ?? 'active'),
              ),
              const SizedBox(height: 12),
              if (_wardType == 'General') ...[
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('General ward capacity'),
                ),
                TextFormField(
                  controller: _generalBedCount,
                  decoration: const InputDecoration(
                    labelText: 'Number of beds (1–50)',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (value) => _integerInRange(value, 1, 50),
                ),
                TextFormField(
                  controller: _generalBedFee,
                  decoration: const InputDecoration(
                    labelText: 'Daily fee per bed (Rs.)',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: _validFee,
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Beds are numbered automatically. The system groups them '
                    'under one capacity room for compatibility with admissions.',
                  ),
                ),
              ] else ...[
                DropdownButtonFormField<int>(
                  initialValue: _rooms.length,
                  decoration: const InputDecoration(
                    labelText: 'Number of rooms (1–10)',
                  ),
                  items: [
                    for (var count = 1; count <= 10; count++)
                      DropdownMenuItem(value: count, child: Text('$count')),
                  ],
                  onChanged: _isSaving
                      ? null
                      : (value) {
                          if (value != null) _setRoomCount(value);
                        },
                ),
                for (var index = 0; index < _rooms.length; index++)
                  _roomFields(index, _rooms[index]),
                if (_formError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Each room supports one or two beds, with a separate '
                    'daily fee per bed. Maximum total: 50 beds.',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _isSaving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _isSaving ? null : _save,
        child: _isSaving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Create Ward'),
      ),
    ],
  );

  Widget _roomFields(int index, _RoomDraft room) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text('Room ${index + 1}'),
        ),
        TextFormField(
          controller: room.number,
          decoration: const InputDecoration(labelText: 'Room number/name'),
          validator: _required,
        ),
        DropdownButtonFormField<int>(
          initialValue: room.bedCount,
          decoration: const InputDecoration(labelText: 'Beds in this room'),
          items: const [
            DropdownMenuItem(value: 1, child: Text('1 bed')),
            DropdownMenuItem(value: 2, child: Text('2 beds')),
          ],
          onChanged: _isSaving
              ? null
              : (value) => setState(() {
                  room.bedCount = value ?? 1;
                  _formError = null;
                }),
        ),
        TextFormField(
          controller: room.fee,
          decoration: const InputDecoration(
            labelText: 'Daily fee per bed (Rs.)',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: _validFee,
        ),
      ],
    ),
  );

  String? _required(String? value) =>
      (value?.trim().isEmpty ?? true) ? 'Required' : null;

  String? _integerInRange(String? value, int minimum, int maximum) {
    final count = int.tryParse(value ?? '');
    if (count == null || count < minimum || count > maximum) {
      return 'Enter a whole number from $minimum to $maximum';
    }
    return null;
  }

  String? _validFee(String? value) {
    final fee = num.tryParse(value?.trim() ?? '');
    if (fee == null || fee < 0) return 'Enter a fee of zero or more';
    return null;
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final wardData = <String, dynamic>{
      'name': _name.text.trim(),
      'ward_type': _wardType,
      'status': _status,
    };
    if (_wardType == 'General') {
      wardData
        ..['bed_count'] = int.parse(_generalBedCount.text)
        ..['daily_bed_fee'] = num.parse(_generalBedFee.text);
    } else {
      final roomNumbers = _rooms
          .map((room) => room.number.text.trim().toLowerCase())
          .toList();
      if (roomNumbers.toSet().length != roomNumbers.length) {
        setState(() => _formError = 'Room numbers must be unique.');
        return;
      }
      wardData['rooms'] = [
        for (final room in _rooms)
          {
            'room_number': room.number.text.trim(),
            'bed_count': room.bedCount,
            'daily_bed_fee': num.parse(room.fee.text.trim()),
          },
      ];
    }
    setState(() => _isSaving = true);
    Navigator.pop(context, wardData);
  }
}

class _RoomDraft {
  _RoomDraft(int index)
    : number = TextEditingController(text: 'Room $index'),
      fee = TextEditingController(text: '0');

  final TextEditingController number;
  final TextEditingController fee;
  int bedCount = 1;

  void dispose() {
    number.dispose();
    fee.dispose();
  }
}
