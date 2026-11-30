/// NEW COMPANY's own company information; no inherited address or registration data.
class CompanyConfig {
  static const companyName = 'NEW COMPANY';
  static const companyAddress = String.fromEnvironment('COMPANY_ADDRESS');
  static const companyPhone = String.fromEnvironment('COMPANY_PHONE');
  static const companyRegistration =
      String.fromEnvironment('COMPANY_REGISTRATION');
}

class BranchBrand {
  final String name, address, logo;
  const BranchBrand(this.name, this.address, this.logo);
  static const alorSetar = BranchBrand('NEW COMPANY', 'No 9 Taman Seri Astana, Fasa 1, Jln Langgar, Hutan Kampung, 05150 Alor Setar, Kedah', 'assets/hasani_management.png');
  static const sungaiPetani = BranchBrand('NEW COMPANY', 'No 70, Jalan Fairuz 4, Kawasan Perusahaan Ringan Bakar Arang, 08000 Sungai Petani, Kedah', 'assets/hasani_management.png');
  static BranchBrand of(String branch) {
    final key = branch.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (key.contains('sungaipetani') || key.contains('testab03')) return sungaiPetani;
    if (key.contains('alorsetar') || key.contains('testab01')) return alorSetar;
    return const BranchBrand('NEW COMPANY / NEW COMPANY', '', '');
  }
}
