import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec'
];

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
String _fmt(DateTime value) => '${value.day} ${_monthNames[value.month - 1]}';

bool _coversDay(BookingItem booking, DateTime day) {
  final selected = _dateOnly(day);
  return !selected.isBefore(_dateOnly(booking.pickupDate)) &&
      !selected.isAfter(_dateOnly(booking.returnDate));
}

BookingItem? _findConflict(
  List<BookingItem> bookings,
  String vehicleId,
  DateTime start,
  DateTime end, {
  String? exceptBookingId,
}) {
  for (final booking in bookings) {
    if (booking.vehicleId == vehicleId &&
        booking.id != exceptBookingId &&
        booking.status != 'cancelled' &&
        start.isBefore(booking.returnDate) &&
        end.isAfter(booking.pickupDate)) {
      return booking;
    }
  }
  return null;
}

class BookingCalendarScreen extends StatefulWidget {
  final UserRole role;
  final List<BookingItem> bookings;
  final List<Vehicle> vehicles;
  final List<BookingCustomer> customers;
  final List<BookingRunner> runners;
  final Future<BookingItem> Function(BookingDraft, {String? bookingId})
      onSaveBooking;
  final Future<void> Function(String bookingId) onCancelBooking;

  const BookingCalendarScreen({
    super.key,
    required this.role,
    required this.bookings,
    required this.vehicles,
    required this.customers,
    required this.runners,
    required this.onSaveBooking,
    required this.onCancelBooking,
  });

  @override
  State<BookingCalendarScreen> createState() => _BookingCalendarScreenState();
}

class _BookingCalendarScreenState extends State<BookingCalendarScreen> {
  DateTime _selectedDate = _dateOnly(DateTime.now());

  List<DateTime> get _days => List.generate(
      7, (index) => _dateOnly(DateTime.now()).add(Duration(days: index)));

  Future<void> _openBookingEditor([BookingItem? existing]) async {
    if (widget.role != UserRole.owner) return;
    final availableVehicles = widget.vehicles
        .where((vehicle) =>
            vehicle.status != 'maintenance' && vehicle.status != 'retired')
        .toList();
    if (availableVehicles.isEmpty || widget.customers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(availableVehicles.isEmpty
              ? 'No bookable vehicles are available.'
              : 'Add a customer record before creating a booking.'),
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _BookingEditorDialog(
        existing: existing,
        bookings: widget.bookings,
        customers: widget.customers,
        runners: widget.runners,
        vehicles: availableVehicles,
        onSave: (draft) async {
          await widget.onSaveBooking(draft, bookingId: existing?.id);
          if (dialogContext.mounted) Navigator.of(dialogContext).pop();
        },
      ),
    );
  }

  Future<void> _cancelBooking(BookingItem booking) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel booking?'),
        content: Text('Cancel the booking for ${booking.customerName}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep booking'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.onCancelBooking(booking.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error is Exception
                ? error.toString()
                : 'Could not cancel this booking.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dayBookings = widget.bookings
        .where((booking) => _coversDay(booking, _selectedDate))
        .toList();
    final isOwner = widget.role == UserRole.owner;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isOwner ? 'Bookings' : 'Assigned Schedule',
                style:
                    const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
              ),
              if (isOwner)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: _openBookingEditor,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New booking'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${_monthNames[_selectedDate.month - 1]} ${_selectedDate.year} · ${isOwner ? 'Fleet Schedule' : 'Runner Schedule'}',
            style: const TextStyle(fontSize: 14, color: AppColors.textSub),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _days.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final day = _days[index];
                final selected = _dateOnly(day) == _dateOnly(_selectedDate);
                final hasEvents =
                    widget.bookings.any((booking) => _coversDay(booking, day));
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => _selectedDate = day),
                  child: Container(
                    width: 54,
                    decoration: BoxDecoration(
                      color: selected ? AppColors.primary : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color:
                            selected ? AppColors.primary : AppColors.cardBorder,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _weekdayNames[day.weekday - 1],
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                selected ? Colors.white70 : AppColors.textSub,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : AppColors.textDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hasEvents
                                ? (selected
                                    ? AppColors.accentAmber
                                    : AppColors.primary)
                                : Colors.transparent,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Scheduled on ${_fmt(_selectedDate)} (${dayBookings.length})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: dayBookings.isEmpty
                ? Center(
                    child: Text(
                      'No bookings on ${_fmt(_selectedDate)}.',
                      style: const TextStyle(color: AppColors.textSub),
                    ),
                  )
                : ListView.separated(
                    itemCount: dayBookings.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final booking = dayBookings[index];
                      return _bookingCard(booking, isOwner);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _bookingCard(BookingItem booking, bool isOwner) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  '${booking.vehiclePlate} · ${booking.vehicleName}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              Chip(label: Text(booking.status.toUpperCase())),
            ],
          ),
          const SizedBox(height: 4),
          Text('Customer: ${booking.customerName}'),
          const SizedBox(height: 6),
          Text('${_fmt(booking.pickupDate)} → ${_fmt(booking.returnDate)}'),
          if (isOwner && booking.totalPrice != null) ...[
            const SizedBox(height: 6),
            Text('Rental total: RM ${booking.totalPrice!.toStringAsFixed(2)}'),
            Text(
                'Deposit: RM ${(booking.depositAmount ?? 0).toStringAsFixed(2)}'),
            Row(
              children: [
                TextButton(
                  onPressed: () => _openBookingEditor(booking),
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () => _cancelBooking(booking),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BookingEditorDialog extends StatefulWidget {
  const _BookingEditorDialog({
    required this.existing,
    required this.bookings,
    required this.customers,
    required this.runners,
    required this.vehicles,
    required this.onSave,
  });

  final BookingItem? existing;
  final List<BookingItem> bookings;
  final List<BookingCustomer> customers;
  final List<BookingRunner> runners;
  final List<Vehicle> vehicles;
  final Future<void> Function(BookingDraft draft) onSave;

  @override
  State<_BookingEditorDialog> createState() => _BookingEditorDialogState();
}

class _BookingEditorDialogState extends State<_BookingEditorDialog> {
  late BookingCustomer _customer;
  late Vehicle _vehicle;
  BookingRunner? _runner;
  late DateTime _pickup;
  late DateTime _return;
  late final TextEditingController _depositController;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _customer = widget.customers.firstWhere(
      (customer) => customer.id == existing?.customerId,
      orElse: () => widget.customers.first,
    );
    _vehicle = widget.vehicles.firstWhere(
      (vehicle) => vehicle.id == existing?.vehicleId,
      orElse: () => widget.vehicles.first,
    );
    _runner = widget.runners.cast<BookingRunner?>().firstWhere(
          (runner) => runner?.id == existing?.assignedRunnerId,
          orElse: () => null,
        );
    final now = DateTime.now();
    _pickup =
        existing?.pickupDate ?? DateTime(now.year, now.month, now.day + 1, 10);
    _return = existing?.returnDate ?? _pickup.add(const Duration(days: 3));
    _depositController = TextEditingController(
      text: (existing?.depositAmount ?? _vehicle.defaultDepositAmount ?? 0)
          .toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _depositController.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool pickup}) async {
    final current = pickup ? _pickup : _return;
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (selected == null) return;
    setState(() {
      final dateAtTen =
          DateTime(selected.year, selected.month, selected.day, 10);
      if (pickup) {
        _pickup = dateAtTen;
        if (!_return.isAfter(_pickup)) {
          _return = _pickup.add(const Duration(days: 1));
        }
      } else {
        _return = dateAtTen;
      }
      _error = null;
    });
  }

  Future<void> _save() async {
    final deposit = double.tryParse(_depositController.text.trim());
    if (!_return.isAfter(_pickup)) {
      setState(() => _error = 'Return time must be after pick-up time.');
      return;
    }
    if (deposit == null || deposit < 0) {
      setState(() => _error = 'Enter a valid non-negative deposit.');
      return;
    }
    if (_vehicle.id == null) {
      setState(() => _error = 'Select a saved vehicle.');
      return;
    }
    final conflict = _findConflict(
      widget.bookings,
      _vehicle.id!,
      _pickup,
      _return,
      exceptBookingId: widget.existing?.id,
    );
    if (conflict != null) {
      setState(() => _error =
          'This vehicle is booked ${_fmt(conflict.pickupDate)}–${_fmt(conflict.returnDate)}. Choose another time or vehicle.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        BookingDraft(
          customerId: _customer.id,
          vehicleId: _vehicle.id!,
          pickupDate: _pickup,
          returnDate: _return,
          depositAmount: deposit,
          runnerId: _runner?.id,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is Exception
            ? error.toString()
            : 'Could not save the booking. Your form is available to retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rate = _vehicle.dailyRate ?? 0;
    final days = calculateRentalDays(_pickup, _return);
    return AlertDialog(
      title: Text(widget.existing == null ? 'New booking' : 'Edit booking'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<BookingCustomer>(
              initialValue: _customer,
              decoration: const InputDecoration(labelText: 'Customer'),
              items: widget.customers
                  .map((customer) => DropdownMenuItem(
                        value: customer,
                        child: Text(customer.fullName),
                      ))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _customer = value ?? _customer),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<Vehicle>(
              initialValue: _vehicle,
              decoration: const InputDecoration(labelText: 'Vehicle'),
              items: widget.vehicles
                  .map((vehicle) => DropdownMenuItem(
                        value: vehicle,
                        child:
                            Text('${vehicle.plateNumber} · ${vehicle.model}'),
                      ))
                  .toList(),
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value == null) return;
                      setState(() {
                        _vehicle = value;
                        if (widget.existing == null) {
                          _depositController.text =
                              (value.defaultDepositAmount ?? 0)
                                  .toStringAsFixed(2);
                        }
                        _error = null;
                      });
                    },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<BookingRunner?>(
              initialValue: _runner,
              decoration: const InputDecoration(labelText: 'Assigned Runner'),
              items: [
                const DropdownMenuItem<BookingRunner?>(
                  value: null,
                  child: Text('Unassigned'),
                ),
                ...widget.runners.map(
                  (runner) => DropdownMenuItem<BookingRunner?>(
                    value: runner,
                    child: Text(runner.fullName),
                  ),
                ),
              ],
              onChanged:
                  _saving ? null : (value) => setState(() => _runner = value),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => _pickDate(pickup: true),
                    child: Text('Pick-up\n${_fmt(_pickup)}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => _pickDate(pickup: false),
                    child: Text('Return\n${_fmt(_return)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _depositController,
              enabled: !_saving,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Deposit (RM)'),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Rental days: $days\nRental total: RM ${(rate * days).toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.dangerRed),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save booking'),
        ),
      ],
    );
  }
}
