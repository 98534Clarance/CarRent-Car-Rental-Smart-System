import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../repositories/handover_repository.dart';

class HandoverLogScreen extends StatefulWidget {
  const HandoverLogScreen({super.key});
  @override
  State<HandoverLogScreen> createState() => _HandoverLogScreenState();
}

class _HandoverLogScreenState extends State<HandoverLogScreen> {
  final _odo = TextEditingController();
  final _liters = TextEditingController();
  final _notes = TextEditingController();
  final _runnerSig = TextEditingController();
  final _customerSig = TextEditingController();
  List<Map<String, dynamic>> _bookings = [];
  String? _booking;
  bool _pickup = true, _damage = false, _saving = false;
  double _fuel = 75;
  String? _error;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final rows = await context.read<HandoverRepository>().assignedBookings(); if (mounted) setState(() { _bookings = rows; _error = null; }); }
    catch (_) { if (mounted) setState(() => _error = 'Could not load assigned bookings.'); }
  }
  @override
  void dispose() { _odo.dispose(); _liters.dispose(); _notes.dispose(); _runnerSig.dispose(); _customerSig.dispose(); super.dispose(); }
  Future<void> _submit() async {
    final odo = int.tryParse(_odo.text.trim());
    final liters = double.tryParse(_liters.text.trim());
    final runnerId = context.read<SupabaseClient>().auth.currentUser?.id;
    if (_booking == null || odo == null || liters == null || liters < 0 || _runnerSig.text.trim().isEmpty || _customerSig.text.trim().isEmpty) {
      setState(() => _error = 'Choose a booking and enter valid mileage, fuel used, and both signatures.'); return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      if (runnerId == null) throw Exception('Sign in again to submit a handover.');
      await context.read<HandoverRepository>().save(HandoverDraft(bookingId: _booking!, runnerId: runnerId, type: _pickup ? 'pickup' : 'return', odometerKm: odo, fuelPercent: _fuel.round(), fuelUsedLiters: liters, notes: _notes.text.trim(), damageReported: _damage, runnerSignature: _runnerSig.text, customerSignature: _customerSig.text));
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Signed handover saved.'))); _odo.clear(); _liters.clear(); _notes.clear(); _runnerSig.clear(); _customerSig.clear(); }
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _saving = false); }
  }
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('Signed vehicle handover', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
    DropdownButtonFormField<String>(value: _booking, decoration: const InputDecoration(labelText: 'Assigned booking'), items: _bookings.map((b) => DropdownMenuItem(value: '${b['booking_id']}', child: Text('${b['vehicle_plate_number']} · ${b['customer_name']}'))).toList(), onChanged: (v) => setState(() => _booking = v)),
    SegmentedButton<bool>(segments: const [ButtonSegment(value: true, label: Text('Pick-up')), ButtonSegment(value: false, label: Text('Return'))], selected: {_pickup}, onSelectionChanged: (v) => setState(() => _pickup = v.first)),
    TextField(controller: _odo, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Odometer (km)')),
    TextField(controller: _liters, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Fuel used since previous handover (litres)')),
    Text('Current fuel level ${_fuel.round()}%'), Slider(value: _fuel, min: 0, max: 100, divisions: 20, onChanged: (v) => setState(() => _fuel = v)),
    TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Condition notes')),
    SwitchListTile(title: const Text('Damage reported'), value: _damage, onChanged: (v) => setState(() => _damage = v)),
    TextField(controller: _runnerSig, decoration: const InputDecoration(labelText: 'Runner signature (type full name)')),
    TextField(controller: _customerSig, decoration: const InputDecoration(labelText: 'Customer signature (type full name)')),
    const Text('Both typed signatures and the timestamp are stored with the completed handover.'),
    FilledButton(onPressed: _saving ? null : _submit, child: Text(_saving ? 'Saving…' : 'Sign and save handover')),
  ]);
}
