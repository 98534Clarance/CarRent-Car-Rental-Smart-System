import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../repositories/handover_repository.dart';

class FuelEfficiencyScreen extends StatelessWidget {
  const FuelEfficiencyScreen({super.key});

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: context.read<HandoverRepository>().fuelEfficiency(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Fuel efficiency is unavailable.'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          if (snapshot.data!.isEmpty) return const Center(child: Text('Complete signed pickup and return handovers with fuel records to see L/km.'));
          return ListView(children: snapshot.data!.map((row) => ListTile(
            title: Text('${row['plate_number']}'),
            subtitle: Text('${row['fuel_used_liters']} L over ${row['distance_km']} km'),
            trailing: Text('${row['liters_per_km']} L/km'),
          )).toList());
        },
      );
}
