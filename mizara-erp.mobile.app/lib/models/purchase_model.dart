import 'dart:convert';

import '../core/utils/format.dart';

/// Extra cash taken from another money book pot (part of the cash taken).
class PotExtra {
  int? pot;
  double amount;
  PotExtra({this.pot, this.amount = 0});

  static List<PotExtra> parse(dynamic json) {
    if (json == null || Fmt.str(json).isEmpty) return [];
    try {
      return (jsonDecode(Fmt.str(json)) as List).map((e) => PotExtra(pot: Fmt.toInt(e['p']), amount: Fmt.toDouble(e['a']))).toList();
    } catch (_) {
      return [];
    }
  }

  static String encode(List<PotExtra> list) =>
      jsonEncode(list.where((x) => x.pot != null && x.amount > 0).map((x) => {'p': x.pot, 'a': x.amount}).toList());
}

/// Purchase money (PurchaseAdvances): cash / bank taken to buy stock, the supplier bills paid from it,
/// trip expenses, and — on settling — the balance returned. Same rules as the web "Purchase Money" page.
class PurchaseEntry {
  int id;
  DateTime date;
  int shopId;
  String shopName;
  String person;
  String purpose;
  double cashTaken;
  double bankTaken;
  int? bankAccount;
  String bankReference;
  String status; // Open / Settled
  DateTime? settleDate;
  double cashReturned;
  double bankReturned;
  int? returnAccount;
  int? pot;        // money book pot the cash was taken from (null = cash box)
  int? returnPot;  // pot the cash balance went back to (null = the same pot)
  List<PotExtra> extras; // extra cash from other pots — part of cashTaken
  String? takeDenoms;    // notes taken out of the main pot: JSON [{t, d, c}]
  String? returnDenoms;  // notes put back in the return pot at settle: JSON [{t, d, c}]
  String remarks;
  String postedYn;
  // list-only totals (from getPurchaseAdvances)
  int billCount;
  double billsAmount;
  double spent;
  double balance;
  String billSuppliers;

  PurchaseEntry({
    this.id = 0,
    DateTime? date,
    this.shopId = 0,
    this.shopName = '',
    this.person = '',
    this.purpose = '',
    this.cashTaken = 0,
    this.bankTaken = 0,
    this.bankAccount,
    this.bankReference = '',
    this.status = 'Open',
    this.settleDate,
    this.cashReturned = 0,
    this.bankReturned = 0,
    this.returnAccount,
    this.pot,
    this.returnPot,
    List<PotExtra>? extras,
    this.takeDenoms,
    this.returnDenoms,
    this.remarks = '',
    this.postedYn = 'N',
    this.billCount = 0,
    this.billsAmount = 0,
    this.spent = 0,
    this.balance = 0,
    this.billSuppliers = '',
  })  : date = date ?? DateTime.now(),
        extras = extras ?? [];

  double get totalTaken => cashTaken + bankTaken;
  double get extraTotal => extras.fold(0.0, (s, x) => s + x.amount);
  /// Cash from the main pot (cash taken − extras).
  double get mainCash => ((cashTaken - extraTotal) * 100).round() / 100;
  bool get isPosted => postedYn == 'Y';
  bool get isSettled => status == 'Settled';

  factory PurchaseEntry.fromJson(Map<String, dynamic> j) {
    int? optInt(dynamic v) {
      final i = Fmt.toInt(v);
      return i > 0 ? i : null;
    }

    return PurchaseEntry(
      id: Fmt.toInt(j['pa_id']),
      date: Fmt.date(j['pa_date']) ?? DateTime.now(),
      shopId: Fmt.toInt(j['pa_shop']),
      shopName: Fmt.str(j['pa_shop_name']),
      person: Fmt.str(j['pa_person']),
      purpose: Fmt.str(j['pa_purpose']),
      cashTaken: Fmt.toDouble(j['pa_cash_taken']),
      bankTaken: Fmt.toDouble(j['pa_bank_taken']),
      bankAccount: optInt(j['pa_bank_account']),
      bankReference: Fmt.str(j['pa_bank_reference']),
      status: Fmt.str(j['pa_status']).isEmpty ? 'Open' : Fmt.str(j['pa_status']),
      settleDate: Fmt.date(j['pa_settle_date']),
      cashReturned: Fmt.toDouble(j['pa_cash_returned']),
      bankReturned: Fmt.toDouble(j['pa_bank_returned']),
      returnAccount: optInt(j['pa_return_account']),
      pot: optInt(j['pa_pot']),
      returnPot: optInt(j['pa_return_pot']),
      extras: PotExtra.parse(j['pa_extra_pots']),
      takeDenoms: j['pa_take_denoms']?.toString(),
      returnDenoms: j['pa_return_denoms']?.toString(),
      remarks: Fmt.str(j['pa_remarks']),
      postedYn: Fmt.str(j['pa_posted_yn']).isEmpty ? 'N' : Fmt.str(j['pa_posted_yn']),
      billCount: Fmt.toInt(j['pa_bill_count']),
      billsAmount: Fmt.toDouble(j['pa_bills_amount']),
      spent: Fmt.toDouble(j['pa_spent']),
      balance: Fmt.toDouble(j['pa_balance']),
      billSuppliers: Fmt.str(j['pa_bill_suppliers']),
    );
  }
}

class PurchaseBill {
  int id;
  DateTime? date;
  String supplierName;
  String billNo;
  double billAmount;
  double paidAmount;
  String details;
  String? filePath;
  String? fileName;

  PurchaseBill({
    this.id = 0,
    this.date,
    this.supplierName = '',
    this.billNo = '',
    this.billAmount = 0,
    this.paidAmount = 0,
    this.details = '',
    this.filePath,
    this.fileName,
  });

  factory PurchaseBill.fromJson(Map<String, dynamic> j) => PurchaseBill(
        id: Fmt.toInt(j['pab_id']),
        date: Fmt.date(j['pab_date']),
        supplierName: Fmt.str(j['pab_supplier_name']),
        billNo: Fmt.str(j['pab_bill_no']),
        billAmount: Fmt.toDouble(j['pab_bill_amount']),
        paidAmount: Fmt.toDouble(j['pab_paid_amount']),
        details: Fmt.str(j['pab_details']),
        filePath: j['pab_file_path']?.toString(),
        fileName: j['pab_file_name']?.toString(),
      );

  Map<String, dynamic> toJson(DateTime fallbackDate) => {
        'pab_id': id,
        'pab_date': Fmt.apiDate(date ?? fallbackDate),
        'pab_supplier_name': supplierName.trim(),
        'pab_bill_no': billNo.trim().isEmpty ? null : billNo.trim(),
        'pab_bill_amount': billAmount,
        'pab_paid_amount': paidAmount,
        'pab_details': details.trim().isEmpty ? null : details.trim(),
        'pab_file_path': filePath,
        'pab_file_name': fileName,
      };
}

/// Trip expense paid out of the purchase money (Expenses row with payment mode "Purchase").
class TripExpense {
  int id;
  DateTime? date;
  int? category;
  String description;
  String paidTo;
  double amount;
  String reference;

  TripExpense({
    this.id = 0,
    this.date,
    this.category,
    this.description = '',
    this.paidTo = '',
    this.amount = 0,
    this.reference = '',
  });

  factory TripExpense.fromJson(Map<String, dynamic> j) => TripExpense(
        id: Fmt.toInt(j['ex_id']),
        date: Fmt.date(j['ex_date']),
        category: Fmt.toInt(j['ex_category']) > 0 ? Fmt.toInt(j['ex_category']) : null,
        description: Fmt.str(j['ex_description']),
        paidTo: Fmt.str(j['ex_paid_to']),
        amount: Fmt.toDouble(j['ex_amount']),
        reference: Fmt.str(j['ex_reference']),
      );

  Map<String, dynamic> toJson(DateTime fallbackDate, int shop) => {
        'ex_id': id,
        'ex_date': Fmt.apiDate(date ?? fallbackDate),
        'ex_shop': shop,
        'ex_category': category,
        'ex_description': description.trim().isEmpty ? null : description.trim(),
        'ex_paid_to': paidTo.trim().isEmpty ? null : paidTo.trim(),
        'ex_amount': amount,
        'ex_reference': reference.trim().isEmpty ? null : reference.trim(),
      };
}

/// Simple id/name pair for shops, bank accounts, suppliers and expense categories.
class Lookup {
  final int id;
  final String name;
  final int? shop;
  final String type;
  const Lookup(this.id, this.name, {this.shop, this.type = ''});
}
