/// Official Hasani Management & Consultancy company information.
class CompanyConfig {
  static const companyName = 'Hasani Management & Consultancy Sdn. Bhd.';
  static const companyAddress = 'Bangunan Ban Bee, 25C (Level 2), Jalan Kampung Baru, 08000 Sungai Petani, Kedah';
  static const companyPhone = '+60 4-424 4800';
  static const companyRegistration = String.fromEnvironment('COMPANY_REGISTRATION');
}

class BranchBrand {
  final String name, address, logo;
  const BranchBrand(this.name, this.address, this.logo);
  static const official = BranchBrand(CompanyConfig.companyName, CompanyConfig.companyAddress, 'assets/hasani_management.png');
  static const alorSetar = official;
  static const sungaiPetani = official;
  static BranchBrand of(String branch) => official;
}
