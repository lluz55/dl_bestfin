/// Rótulos dos períodos do dashboard, na mesma ordem dos índices de
/// `dashboardPeriodProvider` (0 = mês atual).
const List<String> kDashboardPeriodLabels = [
  'Este mês',
  'Semana',
  '3 meses',
  '6 meses',
  'Ano',
];

/// Saudação do cabeçalho do dashboard para a [hour] (0–23) informada,
/// personalizada com [firstName] quando houver.
String dashboardGreeting({required int hour, String? firstName}) {
  final base = hour < 12
      ? 'Bom dia'
      : hour < 18
      ? 'Boa tarde'
      : 'Boa noite';
  return firstName != null ? '$base, $firstName' : base;
}
