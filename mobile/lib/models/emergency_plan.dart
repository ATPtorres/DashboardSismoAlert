class EmergencyPlan {
  const EmergencyPlan({
    this.emergencyNumber = '',
    this.contactName = '',
    this.contactPhone = '',
    this.locationDescription = '',
    this.meetingPoint = '',
  });

  final String emergencyNumber;
  final String contactName;
  final String contactPhone;
  final String locationDescription;
  final String meetingPoint;

  Map<String, String> toJson() => {
        'emergencyNumber': emergencyNumber,
        'contactName': contactName,
        'contactPhone': contactPhone,
        'locationDescription': locationDescription,
        'meetingPoint': meetingPoint,
      };

  factory EmergencyPlan.fromJson(Map<dynamic, dynamic> json) => EmergencyPlan(
        emergencyNumber: json['emergencyNumber']?.toString() ?? '',
        contactName: json['contactName']?.toString() ?? '',
        contactPhone: json['contactPhone']?.toString() ?? '',
        locationDescription: json['locationDescription']?.toString() ?? '',
        meetingPoint: json['meetingPoint']?.toString() ?? '',
      );
}
