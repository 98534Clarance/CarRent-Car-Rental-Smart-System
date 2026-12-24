import 'package:flutter/material.dart';

enum UserRole { owner, runner }

class AppColors {
  static const Color primary = Color(0xFF0E4D64);
  static const Color primaryLight = Color(0xFFEAF3F6);
  static const Color navPill = Color(0xFFCFE3EA);
  static const Color accentAmber = Color(0xFFF2A900);
  static const Color bgSurface = Color(0xFFF6F7F5);
  static const Color textDark = Color(0xFF1B2630);
  static const Color textSub = Color(0xFF5A6A75);
  static const Color border = Color(0xFFB7C2C9);
  static const Color cardBorder = Color(0xFFE1E6E8);

  static const Color availGreen = Color(0xFF2E7D4F);
  static const Color availBg = Color(0xFFDDF0E4);
  static const Color availText = Color(0xFF1D5A37);

  static const Color rentedBlue = Color(0xFF2B5FAE);
  static const Color rentedBg = Color(0xFFDCE7F7);
  static const Color rentedText = Color(0xFF1F4684);

  static const Color maintAmberBg = Color(0xFFFCEBC2);
  static const Color maintAmberText = Color(0xFF7A5300);

  static const Color dangerRed = Color(0xFFC0392B);
  static const Color dangerBg = Color(0xFFFDF2F2);
}

class Vehicle {
  final String? id;
  final String plateNumber;
  final String brand;
  final String model;
  final int year;
  final String color;
  // Runner-safe rows deliberately do not contain a rate.
  final double? dailyRate;
  final double? defaultDepositAmount;
  final int currentMileage;
  final String status; // 'available', 'rented', 'maintenance', 'retired'

  const Vehicle({
    this.id,
    required this.plateNumber,
    required this.brand,
    required this.model,
    required this.year,
    required this.color,
    this.dailyRate,
    this.defaultDepositAmount,
    required this.currentMileage,
    required this.status,
  });

  factory Vehicle.fromDatabaseRow(
    Map<String, dynamic> row, {
    required bool includeRate,
  }) {
    return Vehicle(
      id: row['id'] as String,
      plateNumber: row['plate_number'] as String,
      brand: row['brand'] as String,
      model: row['model'] as String,
      year: (row['year'] as num).toInt(),
      color: (row['color'] as String?) ?? '',
      dailyRate: includeRate ? (row['daily_rate'] as num).toDouble() : null,
      defaultDepositAmount: includeRate
          ? (row['default_deposit_amount'] as num?)?.toDouble() ?? 0
          : null,
      currentMileage: (row['current_mileage'] as num).toInt(),
      status: row['status'] as String,
    );
  }
}

class BookingItem {
  final String id;
  final String customerName;
  final String vehiclePlate;
  final String vehicleName;
  final DateTime pickupDate;
  final DateTime returnDate;
  final double? totalPrice;
  final double? depositAmount;
  final String? customerId;
  final String? vehicleId;
  final String? assignedRunnerId;
  final String status; // 'pending', 'confirmed', 'active', 'completed'
  final String assignedRunner;

  BookingItem({
    required this.id,
    required this.customerName,
    required this.vehiclePlate,
    required this.vehicleName,
    required this.pickupDate,
    required this.returnDate,
    required this.totalPrice,
    this.depositAmount,
    this.customerId,
    this.vehicleId,
    this.assignedRunnerId,
    required this.status,
    required this.assignedRunner,
  });
}

class BookingCustomer {
  const BookingCustomer({required this.id, required this.fullName});

  final String id;
  final String fullName;
}

class BookingRunner {
  const BookingRunner({required this.id, required this.fullName});

  final String id;
  final String fullName;
}

class BookingDraft {
  const BookingDraft({
    required this.customerId,
    required this.vehicleId,
    required this.pickupDate,
    required this.returnDate,
    required this.depositAmount,
    this.runnerId,
  });

  final String customerId;
  final String vehicleId;
  final DateTime pickupDate;
  final DateTime returnDate;
  final double depositAmount;
  final String? runnerId;
}

int calculateRentalDays(DateTime pickup, DateTime dropoff) {
  final seconds = dropoff.difference(pickup).inSeconds;
  if (seconds <= 0) return 0;
  return (seconds / Duration.secondsPerDay).ceil().clamp(1, 999999);
}

double calculateRentalTotal(
    double dailyRate, DateTime pickup, DateTime dropoff) {
  return dailyRate * calculateRentalDays(pickup, dropoff);
}
