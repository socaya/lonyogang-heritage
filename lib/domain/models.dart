import 'dart:convert';
import 'dart:math';

/// Values are stored in integer UGX units: never binary floating-point currency.
/// Native-currency holdings require a separately implemented sourced FX policy.
enum AssetKind { investment, property, savings, other }
enum RecordStatus { estimated, userEntered, verified, stale }
enum EventKind { contribution, withdrawal, dividend, interest, rent, expense, fee, tax, transfer, adjustment, reversal }
enum InterestFrequency { none, daily, weekly, monthly, quarterly, semiAnnual, annual }

/// Human-readable label for the UI + semantics.
String interestFrequencyLabel(InterestFrequency f) => switch (f) {
      InterestFrequency.none => 'Not interest-bearing',
      InterestFrequency.daily => 'Daily',
      InterestFrequency.weekly => 'Weekly',
      InterestFrequency.monthly => 'Monthly',
      InterestFrequency.quarterly => 'Quarterly',
      InterestFrequency.semiAnnual => 'Semi-annual',
      InterestFrequency.annual => 'Annual',
    };

typedef Json = Map<String, dynamic>;

int asInt(Object? value, [int fallback = 0]) => switch (value) {
      int v => v,
      num v => v.toInt(),
      String v => int.tryParse(v) ?? fallback,
      _ => fallback,
    };
String asString(Object? value, [String fallback = '']) => value is String ? value : fallback;
DateTime readDate(Object? v) => DateTime.tryParse(asString(v)) ?? DateTime(2020);

final Random _idRng = Random.secure();
int _idCounter = _idRng.nextInt(1 << 32);
// Ids must be globally unique inside a single install so sync reconciliation
// can treat an id as a key. Microsecond resolution plus a per-process
// random-seeded counter and a random tail gives enough entropy that two
// writes in the same microsecond can't collide.
String makeId() {
  _idCounter = (_idCounter + 1) & 0xffffffff;
  final tail = _idRng.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}-'
      '${_idCounter.toRadixString(16)}-$tail';
}

class WealthAsset {
  final String id;
  final String name;
  final AssetKind kind;
  final String category;
  final int valueUgx;
  final String currency;
  final int ownershipBps; // 10,000 means 100 percent.
  final int costUgx;
  final String institution;
  final String accountNumber; // Portfolio / broker / SACCO reference.
  final String location;
  final RecordStatus status;
  final DateTime valuedAt;
  final String notes;
  final bool archived;
  // Interest posture. interestRateBps is the rate at `interestFrequency`
  // expressed in basis points (10,000 = 100%). A savings account paying
  // 0.9% monthly → interestFrequency=monthly, interestRateBps=90.
  final InterestFrequency interestFrequency;
  final int interestRateBps;
  /// Account statements, title deeds, portfolio reports etc. Stored
  /// encrypted on this device the same way DocumentRecord attachments
  /// are.
  final List<AttachmentRef> attachments;

  const WealthAsset({required this.id, required this.name, required this.kind, this.category = '', required this.valueUgx,
    this.currency = 'UGX',
    this.ownershipBps = 10000, this.costUgx = 0, this.institution = '', this.accountNumber = '',
    this.location = '',
    this.status = RecordStatus.userEntered, required this.valuedAt, this.notes = '', this.archived = false,
    this.interestFrequency = InterestFrequency.none,
    this.interestRateBps = 0,
    this.attachments = const []});

  int get attributableUgx => (valueUgx * ownershipBps) ~/ 10000;
  /// Projected interest for one period at the stored frequency on the
  /// attributable value. Pure helper for the UI pre-fill; the user can
  /// override before posting.
  int get projectedPeriodInterestUgx =>
      interestRateBps == 0 || interestFrequency == InterestFrequency.none
          ? 0
          : (attributableUgx * interestRateBps) ~/ 10000;
  Json toJson() => {'id':id,'name':name,'kind':kind.name,'category':category,'valueUgx':valueUgx,
    if(currency!='UGX')'currency':currency,
    'ownershipBps':ownershipBps,'costUgx':costUgx,'institution':institution,
    'accountNumber':accountNumber,'location':location,
    'status':status.name,'valuedAt':valuedAt.toIso8601String(),'notes':notes,'archived':archived,
    'interestFrequency':interestFrequency.name,
    'interestRateBps':interestRateBps,
    'attachments':attachments.map((a)=>a.toJson()).toList()};
  factory WealthAsset.fromJson(Json j) => WealthAsset(
    id:asString(j['id']),name:asString(j['name']),
    kind:AssetKind.values.firstWhere((x)=>x.name==j['kind'],orElse:()=>AssetKind.other),
    category:asString(j['category']),valueUgx:asInt(j['valueUgx']),
    currency:asString(j['currency'],'UGX').toUpperCase(),
    ownershipBps:asInt(j['ownershipBps'],10000).clamp(0,10000).toInt(),costUgx:asInt(j['costUgx']),
    institution:asString(j['institution']),accountNumber:asString(j['accountNumber']),
    location:asString(j['location']),
    status:RecordStatus.values.firstWhere((x)=>x.name==j['status'],orElse:()=>RecordStatus.userEntered),
    valuedAt:readDate(j['valuedAt']),notes:asString(j['notes']),archived:j['archived']==true,
    interestFrequency:InterestFrequency.values.firstWhere(
        (x)=>x.name==j['interestFrequency'],orElse:()=>InterestFrequency.none),
    interestRateBps:asInt(j['interestRateBps']),
    attachments:(j['attachments'] as List<dynamic>? ?? const [])
      .map((e)=>AttachmentRef.fromJson(Map<String,dynamic>.from(e as Map))).toList());
  WealthAsset copyWith({bool? archived,int? valueUgx,String? currency,DateTime? valuedAt,RecordStatus? status,String? accountNumber,String? institution,String? category,InterestFrequency? interestFrequency,int? interestRateBps,List<AttachmentRef>? attachments}) => WealthAsset(id:id,name:name,kind:kind,
    category:category??this.category,valueUgx:valueUgx??this.valueUgx,
    currency:currency??this.currency,
    ownershipBps:ownershipBps,costUgx:costUgx,institution:institution??this.institution,
    accountNumber:accountNumber??this.accountNumber,
    location:location,status:status??this.status,
    valuedAt:valuedAt??this.valuedAt,notes:notes,archived:archived??this.archived,
    interestFrequency:interestFrequency??this.interestFrequency,
    interestRateBps:interestRateBps??this.interestRateBps,
    attachments:attachments??this.attachments);
}

class Liability {
  final String id;
  final String name;
  final String category; // "Mortgage", "SACCO loan", etc.
  final String lender;
  final String accountNumber; // Loan reference.
  final int outstandingUgx;
  final int principalUgx;
  final int ownershipBps; // 10,000 means 100% owner responsibility.
  final String currency;
  final String? propertyId;
  final DateTime asOf;
  final DateTime? dueAt;
  final String notes;
  final bool archived;
  const Liability({
    required this.id,
    required this.name,
    this.category = '',
    this.lender = '',
    this.accountNumber = '',
    required this.outstandingUgx,
    this.principalUgx = 0,
    this.ownershipBps = 10000,
    this.currency = 'UGX',
    this.propertyId,
    required this.asOf,
    this.dueAt,
    this.notes = '',
    this.archived = false,
  });
  int get attributableUgx => (outstandingUgx * ownershipBps) ~/ 10000;
  Json toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'lender': lender,
        'accountNumber': accountNumber,
        'outstandingUgx': outstandingUgx,
        'principalUgx': principalUgx,
        if (ownershipBps != 10000) 'ownershipBps': ownershipBps,
        if (currency != 'UGX') 'currency': currency,
        'propertyId': propertyId,
        'asOf': asOf.toIso8601String(),
        'dueAt': dueAt?.toIso8601String(),
        'notes': notes,
        'archived': archived,
      };
  factory Liability.fromJson(Json j) => Liability(
        id: asString(j['id']),
        name: asString(j['name']),
        category: asString(j['category']),
        lender: asString(j['lender']),
        accountNumber: asString(j['accountNumber']),
        outstandingUgx: asInt(j['outstandingUgx']),
        principalUgx: asInt(j['principalUgx']),
        ownershipBps: asInt(j['ownershipBps'], 10000).clamp(0, 10000).toInt(),
        currency: asString(j['currency'], 'UGX').toUpperCase(),
        propertyId: j['propertyId'] as String?,
        asOf: readDate(j['asOf']),
        dueAt: j['dueAt'] == null ? null : readDate(j['dueAt']),
        notes: asString(j['notes']),
        archived: j['archived'] == true,
      );
  Liability copyWith({
    bool? archived,
    int? outstandingUgx,
    int? principalUgx,
    int? ownershipBps,
    String? currency,
    DateTime? dueAt,
  }) =>
      Liability(
        id: id,
        name: name,
        category: category,
        lender: lender,
        accountNumber: accountNumber,
        outstandingUgx: outstandingUgx ?? this.outstandingUgx,
        principalUgx: principalUgx ?? this.principalUgx,
        ownershipBps: ownershipBps ?? this.ownershipBps,
        currency: currency ?? this.currency,
        propertyId: propertyId,
        asOf: asOf,
        dueAt: dueAt ?? this.dueAt,
        notes: notes,
        archived: archived ?? this.archived,
      );
}

class LedgerEvent {
  final String id;
  final String description;
  final EventKind kind;
  final int amountUgx;
  final DateTime occurredAt;
  final String? assetId;
  final String? reversalOf;
  final String notes;
  /// Receipts, statements, invoices related to this transaction. Stored
  /// encrypted on-device the same way DocumentRecord attachments are.
  final List<AttachmentRef> attachments;
  const LedgerEvent({
    required this.id,
    required this.description,
    required this.kind,
    required this.amountUgx,
    required this.occurredAt,
    this.assetId,
    this.reversalOf,
    this.notes = '',
    this.attachments = const [],
  });
  Json toJson() => {
        'id': id,
        'description': description,
        'kind': kind.name,
        'amountUgx': amountUgx,
        'occurredAt': occurredAt.toIso8601String(),
        'assetId': assetId,
        'reversalOf': reversalOf,
        'notes': notes,
        'attachments': attachments.map((a) => a.toJson()).toList(),
      };
  factory LedgerEvent.fromJson(Json j) => LedgerEvent(
        id: asString(j['id']),
        description: asString(j['description']),
        kind: EventKind.values.firstWhere((x) => x.name == j['kind'],
            orElse: () => EventKind.adjustment),
        amountUgx: asInt(j['amountUgx']),
        occurredAt: readDate(j['occurredAt']),
        assetId: j['assetId'] as String?,
        reversalOf: j['reversalOf'] as String?,
        notes: asString(j['notes']),
        attachments: (j['attachments'] as List<dynamic>? ?? const [])
            .map((e) => AttachmentRef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
  LedgerEvent copyWith({List<AttachmentRef>? attachments}) => LedgerEvent(
        id: id,
        description: description,
        kind: kind,
        amountUgx: amountUgx,
        occurredAt: occurredAt,
        assetId: assetId,
        reversalOf: reversalOf,
        notes: notes,
        attachments: attachments ?? this.attachments,
      );
}

class WealthGoal {
  final String id;final String name;final int targetUgx;final int savedUgx;final DateTime? targetDate;
  const WealthGoal({required this.id,required this.name,required this.targetUgx,this.savedUgx=0,this.targetDate});
  Json toJson()=>{'id':id,'name':name,'targetUgx':targetUgx,'savedUgx':savedUgx,'targetDate':targetDate?.toIso8601String()};
  factory WealthGoal.fromJson(Json j)=>WealthGoal(id:asString(j['id']),name:asString(j['name']),targetUgx:asInt(j['targetUgx']),
    savedUgx:asInt(j['savedUgx']),targetDate:j['targetDate']==null?null:readDate(j['targetDate']));
}

class LegacyContact {
  final String id;
  final String name;
  final String relationship;
  final String instructions;
  final String email;
  final String phone;
  const LegacyContact({
    required this.id,
    required this.name,
    required this.relationship,
    this.instructions = '',
    this.email = '',
    this.phone = '',
  });
  Json toJson() => {
        'id': id,
        'name': name,
        'relationship': relationship,
        'instructions': instructions,
        if (email.isNotEmpty) 'email': email,
        if (phone.isNotEmpty) 'phone': phone,
      };
  factory LegacyContact.fromJson(Json j) => LegacyContact(
        id: asString(j['id']),
        name: asString(j['name']),
        relationship: asString(j['relationship']),
        instructions: asString(j['instructions']),
        email: asString(j['email']),
        phone: asString(j['phone']),
      );
}

class ReminderRecord {
  final String id;final String title;final DateTime dueAt;final bool completed;
  const ReminderRecord({required this.id,required this.title,required this.dueAt,this.completed=false});
  Json toJson()=>{'id':id,'title':title,'dueAt':dueAt.toIso8601String(),'completed':completed};
  factory ReminderRecord.fromJson(Json j)=>ReminderRecord(id:asString(j['id']),title:asString(j['title']),
    dueAt:readDate(j['dueAt']),completed:j['completed']==true);
  ReminderRecord toggle()=>ReminderRecord(id:id,title:title,dueAt:dueAt,completed:!completed);
}

class PortfolioState {
  final String ownerName;
  final bool onboardingDone;
  final List<WealthAsset> assets;
  final List<Liability> liabilities;
  final List<LedgerEvent> events;
  final List<WealthGoal> goals;
  final List<LegacyContact> contacts;
  final List<ReminderRecord> reminders;
  final List<DocumentRecord> documents;
  final List<BeneficiaryRecord> beneficiaries;
  final List<ValuationRecord> valuations;
  final List<ExpenseRecord> expenses;
  final NotificationOptions notificationOptions;
  final List<FxRate> fxRates;
  final List<ScheduledContribution> scheduled;
  /// Target weights by asset id, stored as basis points (10,000 = 100%).
  final Map<String,int> targetWeightsBps;
  /// Dismissed alerts, keyed `source:sourceId:isoOccurrence`. The notification
  /// center suppresses an entry whose key is present until the underlying
  /// record moves to a later occurrence (e.g. reminder dueAt changes).
  final Set<String> dismissedAlertKeys;
  /// Institutions the user has entered at least once. Investment / savings
  /// forms show them as a dropdown so the second write is a tap instead
  /// of a re-type, while still accepting a new "Other..." entry.
  final Set<String> knownInstitutions;
  const PortfolioState({this.ownerName='',this.onboardingDone=false,this.assets=const [],this.liabilities=const [],
    this.events=const [],this.goals=const [],this.contacts=const [],this.reminders=const [],
    this.documents=const [],this.beneficiaries=const [],this.valuations=const [],
    this.expenses=const [],
    this.notificationOptions=const NotificationOptions(),
    this.fxRates=const [],this.scheduled=const [],
    this.targetWeightsBps=const <String,int>{},
    this.dismissedAlertKeys=const <String>{},
    this.knownInstitutions=const <String>{}});
  Json toJson()=>{'schemaVersion':2,'ownerName':ownerName,'onboardingDone':onboardingDone,
    'assets':assets.map((x)=>x.toJson()).toList(),'liabilities':liabilities.map((x)=>x.toJson()).toList(),
    'events':events.map((x)=>x.toJson()).toList(),'goals':goals.map((x)=>x.toJson()).toList(),
    'contacts':contacts.map((x)=>x.toJson()).toList(),'reminders':reminders.map((x)=>x.toJson()).toList(),
    'documents':documents.map((x)=>x.toJson()).toList(),
    'beneficiaries':beneficiaries.map((x)=>x.toJson()).toList(),
    'valuations':valuations.map((x)=>x.toJson()).toList(),
    'expenses':expenses.map((x)=>x.toJson()).toList(),
    'notificationOptions':notificationOptions.toJson(),
    'fxRates':fxRates.map((x)=>x.toJson()).toList(),
    'scheduled':scheduled.map((x)=>x.toJson()).toList(),
    'targetWeightsBps':targetWeightsBps,
    'dismissedAlertKeys':dismissedAlertKeys.toList(),
    'knownInstitutions':knownInstitutions.toList()};
  factory PortfolioState.fromJson(Json j) {
    final v=asInt(j['schemaVersion']);
    if (v!=1 && v!=2) throw const FormatException('Unsupported portfolio data schema');
    List<T> read<T>(String key,T Function(Json) parse)=>(j[key] as List<dynamic>? ?? const [])
      .map((x)=>parse(Map<String,dynamic>.from(x as Map))).toList();
    final weightsRaw=j['targetWeightsBps'];
    final weights=<String,int>{};
    if (weightsRaw is Map) {
      weightsRaw.forEach((k,x){weights[k.toString()]=asInt(x).clamp(0,10000).toInt();});
    }
    return PortfolioState(ownerName:asString(j['ownerName']),onboardingDone:j['onboardingDone']==true,
      assets:read('assets',WealthAsset.fromJson),liabilities:read('liabilities',Liability.fromJson),
      events:read('events',LedgerEvent.fromJson),goals:read('goals',WealthGoal.fromJson),
      contacts:read('contacts',LegacyContact.fromJson),reminders:read('reminders',ReminderRecord.fromJson),
      documents:read('documents',DocumentRecord.fromJson),
      beneficiaries:read('beneficiaries',BeneficiaryRecord.fromJson),
      valuations:read('valuations',ValuationRecord.fromJson),
      expenses:read('expenses',ExpenseRecord.fromJson),
      fxRates:read('fxRates',FxRate.fromJson),
      scheduled:read('scheduled',ScheduledContribution.fromJson),
      targetWeightsBps:weights,
      dismissedAlertKeys:(j['dismissedAlertKeys'] as List<dynamic>? ?? const [])
          .map((e)=>e.toString()).toSet(),
      knownInstitutions:(j['knownInstitutions'] as List<dynamic>? ?? const [])
          .map((e)=>e.toString()).toSet(),
      notificationOptions:NotificationOptions.fromJson(j['notificationOptions'] is Map ? Map<String,dynamic>.from(j['notificationOptions'] as Map) : <String,dynamic>{}));
  }
  String encode()=>jsonEncode(toJson());
}

/// A manually-recorded or synced foreign-exchange rate. Keeps the integer
/// `ugxPerUnit` for backward compatibility while optionally storing higher
/// precision `ugxPerUnitMicros` (1 UGX = 1,000,000 micros) for low-unit
/// regional currencies like TZS, RWF, and KES.
class FxRate {
  final String currency;
  final int ugxPerUnit;
  final int? ugxPerUnitMicros;
  final DateTime asOf;
  final String source;
  const FxRate({
    required this.currency,
    required this.ugxPerUnit,
    this.ugxPerUnitMicros,
    required this.asOf,
    this.source = '',
  });
  double get effectiveRate =>
      ugxPerUnitMicros != null ? ugxPerUnitMicros! / 1000000.0 : ugxPerUnit.toDouble();
  Json toJson() => {
        'currency': currency,
        'ugxPerUnit': ugxPerUnit,
        if (ugxPerUnitMicros != null) 'ugxPerUnitMicros': ugxPerUnitMicros,
        'asOf': asOf.toIso8601String(),
        'source': source,
      };
  factory FxRate.fromJson(Json j) => FxRate(
        currency: asString(j['currency']).toUpperCase(),
        ugxPerUnit: asInt(j['ugxPerUnit']),
        ugxPerUnitMicros: j['ugxPerUnitMicros'] == null ? null : asInt(j['ugxPerUnitMicros']),
        asOf: readDate(j['asOf']),
        source: asString(j['source']),
      );
}

enum ContributionFrequency { weekly, monthly, quarterly, annually }
int frequencyDays(ContributionFrequency f)=>switch(f){
  ContributionFrequency.weekly=>7,ContributionFrequency.monthly=>30,
  ContributionFrequency.quarterly=>91,ContributionFrequency.annually=>365};

DateTime _addCalendarMonths(DateTime base, int months) {
  final totalMonths = (base.year * 12 + (base.month - 1)) + months;
  final targetYear = totalMonths ~/ 12;
  final targetMonth = (totalMonths % 12) + 1;
  final lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
  final day = base.day > lastDayOfMonth ? lastDayOfMonth : base.day;
  return base.isUtc
      ? DateTime.utc(targetYear, targetMonth, day, base.hour, base.minute, base.second)
      : DateTime(targetYear, targetMonth, day, base.hour, base.minute, base.second);
}

/// A recurring contribution schedule. The next-fire date is a display and
/// scheduling anchor; actual posting still produces a regular LedgerEvent.
class ScheduledContribution {
  final String id;
  final String name;
  final int amountUgx;
  final String? assetId;
  final ContributionFrequency frequency;
  final DateTime nextFire;
  final DateTime? lastFired;
  final bool active;
  const ScheduledContribution({required this.id,required this.name,
    required this.amountUgx,this.assetId,required this.frequency,
    required this.nextFire,this.lastFired,this.active=true});
  Json toJson()=>{'id':id,'name':name,'amountUgx':amountUgx,'assetId':assetId,
    'frequency':frequency.name,'nextFire':nextFire.toIso8601String(),
    'lastFired':lastFired?.toIso8601String(),'active':active};
  factory ScheduledContribution.fromJson(Json j)=>ScheduledContribution(
    id:asString(j['id']),name:asString(j['name']),amountUgx:asInt(j['amountUgx']),
    assetId:j['assetId'] as String?,
    frequency:ContributionFrequency.values.firstWhere((x)=>x.name==j['frequency'],
      orElse:()=>ContributionFrequency.monthly),
    nextFire:readDate(j['nextFire']),
    lastFired:j['lastFired']==null?null:readDate(j['lastFired']),
    active:j['active']!=false);
  ScheduledContribution advance({DateTime? firedAt}) {
    final anchor = firedAt ?? nextFire;
    final DateTime next = switch (frequency) {
      ContributionFrequency.weekly => anchor.add(const Duration(days: 7)),
      ContributionFrequency.monthly => _addCalendarMonths(anchor, 1),
      ContributionFrequency.quarterly => _addCalendarMonths(anchor, 3),
      ContributionFrequency.annually => _addCalendarMonths(anchor, 12),
    };
    return ScheduledContribution(
      id: id,
      name: name,
      amountUgx: amountUgx,
      assetId: assetId,
      frequency: frequency,
      nextFire: next,
      lastFired: anchor,
      active: active,
    );
  }
  ScheduledContribution withActive(bool value)=>ScheduledContribution(
    id:id,name:name,amountUgx:amountUgx,assetId:assetId,frequency:frequency,
    nextFire:nextFire,lastFired:lastFired,active:value);
}


/// A catalog record plus an optional encrypted file attachment stored on the
/// device. The attachment is referenced by relative path; its bytes are
/// AES-GCM encrypted at rest and decrypted on demand for preview.
class DocumentRecord {
  final String id;
  final String title;
  final String category;
  final String? linkedAssetId;
  final DateTime? issuedAt;
  final DateTime? expiresAt;
  final String notes;
  final bool archived;
  final AttachmentRef? attachment;
  const DocumentRecord({required this.id,required this.title,required this.category,
    this.linkedAssetId,this.issuedAt,this.expiresAt,this.notes='',this.archived=false,
    this.attachment});
  Json toJson()=>{'id':id,'title':title,'category':category,'linkedAssetId':linkedAssetId,
    'issuedAt':issuedAt?.toIso8601String(),'expiresAt':expiresAt?.toIso8601String(),
    'notes':notes,'archived':archived,
    if(attachment!=null)'attachment':attachment!.toJson()};
  factory DocumentRecord.fromJson(Json j)=>DocumentRecord(id:asString(j['id']),
    title:asString(j['title']),category:asString(j['category'],'Other'),
    linkedAssetId:j['linkedAssetId'] as String?,
    issuedAt:j['issuedAt']==null?null:readDate(j['issuedAt']),
    expiresAt:j['expiresAt']==null?null:readDate(j['expiresAt']),
    notes:asString(j['notes']),archived:j['archived']==true,
    attachment:j['attachment'] is Map
      ? AttachmentRef.fromJson(Map<String,dynamic>.from(j['attachment'] as Map))
      : null);
  DocumentRecord copyWith({bool? archived,AttachmentRef? attachment,bool clearAttachment=false})=>
    DocumentRecord(id:id,title:title,category:category,
      linkedAssetId:linkedAssetId,issuedAt:issuedAt,expiresAt:expiresAt,notes:notes,
      archived:archived??this.archived,
      attachment:clearAttachment?null:(attachment??this.attachment));
}

/// Reference to an encrypted-at-rest file in the app's private documents
/// directory. The hash lets us verify integrity before decryption. When
/// [serverId] is non-null the same ciphertext has been uploaded to the
/// online backend under that id so other devices can pull it; the server
/// treats the bytes as opaque.
class AttachmentRef {
  final String originalFilename;
  final String mimeType;
  final String relativePath;
  final int sizeBytes;
  final String sha256Hex;
  final DateTime addedAt;
  final String? serverId;
  const AttachmentRef({required this.originalFilename,required this.mimeType,
    required this.relativePath,required this.sizeBytes,required this.sha256Hex,
    required this.addedAt,this.serverId});
  Json toJson()=>{'originalFilename':originalFilename,'mimeType':mimeType,
    'relativePath':relativePath,'sizeBytes':sizeBytes,'sha256Hex':sha256Hex,
    'addedAt':addedAt.toIso8601String(),
    if(serverId!=null)'serverId':serverId};
  factory AttachmentRef.fromJson(Json j)=>AttachmentRef(
    originalFilename:asString(j['originalFilename']),
    mimeType:asString(j['mimeType'],'application/octet-stream'),
    relativePath:asString(j['relativePath']),
    sizeBytes:asInt(j['sizeBytes']),
    sha256Hex:asString(j['sha256Hex']),
    addedAt:readDate(j['addedAt']),
    serverId:j['serverId'] as String?);
  AttachmentRef withServerId(String id)=>AttachmentRef(
    originalFilename:originalFilename,mimeType:mimeType,
    relativePath:relativePath,sizeBytes:sizeBytes,sha256Hex:sha256Hex,
    addedAt:addedAt,serverId:id);
}

/// A single itemized line on an [ExpenseRecord] (e.g. "2.5 kg Beef @ UGX 18,000").
class ExpenseLineItem {
  final String name;
  final double quantity;
  final String unit;
  final int unitCostUgx;

  const ExpenseLineItem({
    required this.name,
    this.quantity = 1,
    this.unit = 'pcs',
    required this.unitCostUgx,
  });

  int get lineTotalUgx => (quantity * unitCostUgx).round();

  Json toJson() => {
        'name': name,
        'quantity': quantity,
        'unit': unit,
        'unitCostUgx': unitCostUgx,
      };

  factory ExpenseLineItem.fromJson(Json j) => ExpenseLineItem(
        name: asString(j['name']),
        quantity: (j['quantity'] is num)
            ? (j['quantity'] as num).toDouble()
            : double.tryParse(j['quantity']?.toString() ?? '') ?? 1,
        unit: asString(j['unit'], 'pcs'),
        unitCostUgx: asInt(j['unitCostUgx']),
      );

  ExpenseLineItem copyWith({
    String? name,
    double? quantity,
    String? unit,
    int? unitCostUgx,
  }) =>
      ExpenseLineItem(
        name: name ?? this.name,
        quantity: quantity ?? this.quantity,
        unit: unit ?? this.unit,
        unitCostUgx: unitCostUgx ?? this.unitCostUgx,
      );
}

/// Daily purchase / expense record. Separate from LedgerEvent because an
/// expense is consumer-facing (receipt, merchant, category, payment
/// method, unit cost, quantities, line items) and users think of it as
/// "what did I spend today", not an entry on the portfolio ledger. When
/// `assetId` is set the matching asset's current value is reduced by
/// `amountUgx` on write — mirrors the Record-deposit button on AssetDetails.
class ExpenseRecord {
  final String id;
  final String description;
  final String category; // Food, Transport, Housing, …
  final String merchant;
  final int amountUgx;
  final double? quantity;
  final String unit; // pcs, kg, L, hrs, days, pack, box, trip, month…
  final int? unitCostUgx;
  final int taxUgx;
  final String receiptNumber;
  final String currency;
  final List<ExpenseLineItem> items;
  final DateTime occurredAt;
  final String paymentMethod; // Cash, MoMo, Bank card, Cheque, Other
  final String? assetId; // Optional: account the money came from.
  final String notes;
  final AttachmentRef? receipt;
  final bool archived;
  const ExpenseRecord({
    required this.id,
    required this.description,
    this.category = '',
    this.merchant = '',
    required this.amountUgx,
    this.quantity,
    this.unit = '',
    this.unitCostUgx,
    this.taxUgx = 0,
    this.receiptNumber = '',
    this.currency = 'UGX',
    this.items = const [],
    required this.occurredAt,
    this.paymentMethod = '',
    this.assetId,
    this.notes = '',
    this.receipt,
    this.archived = false,
  });

  bool get hasItemizedDetails =>
      items.isNotEmpty || (quantity != null && unitCostUgx != null);

  int get subtotalUgx {
    if (items.isNotEmpty) {
      return items.fold<int>(0, (s, item) => s + item.lineTotalUgx);
    }
    if (quantity != null && unitCostUgx != null) {
      return (quantity! * unitCostUgx!).round();
    }
    return (amountUgx - taxUgx).clamp(0, amountUgx);
  }

  /// Auto-generates a clean, deterministic receipt reference when the user
  /// has not entered a merchant/EFRIS receipt number.
  String get effectiveReceiptNumber {
    if (receiptNumber.trim().isNotEmpty) return receiptNumber.trim();
    final d = occurredAt;
    final stamp =
        '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';
    final tail = id.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final suffix = tail.length >= 4 ? tail.substring(tail.length - 4) : tail.padLeft(4, '0');
    return 'LG-$stamp-$suffix';
  }

  static String formatQty(double q) =>
      q == q.roundToDouble() ? q.round().toString() : q.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');

  Json toJson() => {
        'id': id,
        'description': description,
        'category': category,
        'merchant': merchant,
        'amountUgx': amountUgx,
        if (quantity != null) 'quantity': quantity,
        if (unit.isNotEmpty) 'unit': unit,
        if (unitCostUgx != null) 'unitCostUgx': unitCostUgx,
        if (taxUgx > 0) 'taxUgx': taxUgx,
        if (receiptNumber.isNotEmpty) 'receiptNumber': receiptNumber,
        if (currency != 'UGX') 'currency': currency,
        if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
        'occurredAt': occurredAt.toIso8601String(),
        'paymentMethod': paymentMethod,
        if (assetId != null) 'assetId': assetId,
        'notes': notes,
        if (receipt != null) 'receipt': receipt!.toJson(),
        'archived': archived,
      };
  factory ExpenseRecord.fromJson(Json j) => ExpenseRecord(
        id: asString(j['id']),
        description: asString(j['description']),
        category: asString(j['category']),
        merchant: asString(j['merchant']),
        amountUgx: asInt(j['amountUgx']),
        quantity: j['quantity'] is num
            ? (j['quantity'] as num).toDouble()
            : double.tryParse(j['quantity']?.toString() ?? ''),
        unit: asString(j['unit']),
        unitCostUgx: j['unitCostUgx'] == null ? null : asInt(j['unitCostUgx']),
        taxUgx: asInt(j['taxUgx']),
        receiptNumber: asString(j['receiptNumber']),
        currency: asString(j['currency'], 'UGX'),
        items: (j['items'] as List? ?? const [])
            .whereType<Map>()
            .map((x) => ExpenseLineItem.fromJson(Map<String, dynamic>.from(x)))
            .toList(),
        occurredAt: readDate(j['occurredAt']),
        paymentMethod: asString(j['paymentMethod']),
        assetId: j['assetId'] as String?,
        notes: asString(j['notes']),
        receipt: j['receipt'] is Map
            ? AttachmentRef.fromJson(Map<String, dynamic>.from(j['receipt'] as Map))
            : null,
        archived: j['archived'] == true,
      );
  ExpenseRecord copyWith({
    bool? archived,
    AttachmentRef? receipt,
    bool clearReceipt = false,
    double? quantity,
    String? unit,
    int? unitCostUgx,
    int? taxUgx,
    String? receiptNumber,
    String? currency,
    List<ExpenseLineItem>? items,
  }) =>
      ExpenseRecord(
        id: id,
        description: description,
        category: category,
        merchant: merchant,
        amountUgx: amountUgx,
        quantity: quantity ?? this.quantity,
        unit: unit ?? this.unit,
        unitCostUgx: unitCostUgx ?? this.unitCostUgx,
        taxUgx: taxUgx ?? this.taxUgx,
        receiptNumber: receiptNumber ?? this.receiptNumber,
        currency: currency ?? this.currency,
        items: items ?? this.items,
        occurredAt: occurredAt,
        paymentMethod: paymentMethod,
        assetId: assetId,
        notes: notes,
        receipt: clearReceipt ? null : (receipt ?? this.receipt),
        archived: archived ?? this.archived,
      );
}

/// A planning note, NOT a registered beneficiary nomination or legal instrument.
class BeneficiaryRecord {
  final String id;
  final String name;
  final String relationship;
  final int intendedShareBps;
  final String notes;
  const BeneficiaryRecord({required this.id,required this.name,required this.relationship,
    this.intendedShareBps=0,this.notes=''});
  Json toJson()=>{'id':id,'name':name,'relationship':relationship,
    'intendedShareBps':intendedShareBps,'notes':notes};
  factory BeneficiaryRecord.fromJson(Json j)=>BeneficiaryRecord(id:asString(j['id']),
    name:asString(j['name']),relationship:asString(j['relationship']),
    intendedShareBps:asInt(j['intendedShareBps']).clamp(0,10000).toInt(),
    notes:asString(j['notes']));
}

class ValuationRecord {
  final String id;
  final String assetId;
  final int fullValueUgx;
  final DateTime asOf;
  final String source;
  final String notes;
  const ValuationRecord({required this.id,required this.assetId,required this.fullValueUgx,
    required this.asOf,required this.source,this.notes=''});
  Json toJson()=>{'id':id,'assetId':assetId,'fullValueUgx':fullValueUgx,
    'asOf':asOf.toIso8601String(),'source':source,'notes':notes};
  factory ValuationRecord.fromJson(Json j)=>ValuationRecord(id:asString(j['id']),
    assetId:asString(j['assetId']),fullValueUgx:asInt(j['fullValueUgx']),
    asOf:readDate(j['asOf']),source:asString(j['source']),notes:asString(j['notes']));
}

class NotificationOptions {
  final bool upcomingReminders;
  final bool expiringDocuments;
  final bool staleValuations;
  const NotificationOptions({this.upcomingReminders=true,
    this.expiringDocuments=true,this.staleValuations=true});
  Json toJson()=>{'upcomingReminders':upcomingReminders,
    'expiringDocuments':expiringDocuments,'staleValuations':staleValuations};
  factory NotificationOptions.fromJson(Json j)=>NotificationOptions(
    upcomingReminders:j['upcomingReminders']!=false,
    expiringDocuments:j['expiringDocuments']!=false,
    staleValuations:j['staleValuations']!=false);
  NotificationOptions copyWith({bool? upcomingReminders,bool? expiringDocuments,
    bool? staleValuations})=>NotificationOptions(
      upcomingReminders:upcomingReminders??this.upcomingReminders,
      expiringDocuments:expiringDocuments??this.expiringDocuments,
      staleValuations:staleValuations??this.staleValuations);
}
