import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/api_service.dart';
import '../theme.dart';
import '../services/behavioral_service.dart';

class BehaviorInsightsScreen extends StatefulWidget {
  final String username;

  const BehaviorInsightsScreen({super.key, required this.username});

  @override
  State<BehaviorInsightsScreen> createState() => _BehaviorInsightsScreenState();
}

class _BehaviorInsightsScreenState extends State<BehaviorInsightsScreen> {
  List<SessionData> _allSessions = [];
  bool _isLoading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final sessions = await ApiService.fetchAllSessions(widget.username);
      print("[INSIGHTS] Fetched sessions: ${sessions.length}");
      if (mounted) {
        setState(() {
          _allSessions = sessions;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Behavioral Insights'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: AppTheme.primaryLight),
            onPressed: _loadData,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        color: AppTheme.primaryLight,
        backgroundColor: AppTheme.bgElevated,
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [AppTheme.bgBase, AppTheme.bgSurface],
            ),
          ),
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _error.isNotEmpty
                  ? ListView(
                      children: [
                        SizedBox(height: MediaQuery.of(context).size.height * 0.4),
                        Center(child: Text('Error: $_error', style: const TextStyle(color: AppTheme.danger))),
                      ],
                    )
                  : _allSessions.isEmpty
                      ? ListView(
                          children: [
                            SizedBox(height: MediaQuery.of(context).size.height * 0.3),
                            _buildEmptyState(),
                          ],
                        )
                      : _buildContent(),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.auto_awesome, size: 64, color: AppTheme.primary.withOpacity(0.3)),
          const SizedBox(height: 16),
          const Text('No behavioral data yet', style: TextStyle(color: AppTheme.textMuted, fontSize: 18)),
          const SizedBox(height: 8),
          const Text('Your login patterns will appear here.', style: TextStyle(color: AppTheme.textMuted, fontSize: 14)),
        ],
      ),
    );
  }

  Widget _buildContent() {
    // Group hours into 24 bins, tracking normal vs anomaly
    final normalBins = List<int>.filled(24, 0);
    final anomalyBins = List<int>.filled(24, 0);
    
    for (var s in _allSessions) {
      int binIdx = s.hour % 24;
      if (s.isAnomaly) {
        anomalyBins[binIdx]++;
      } else {
        normalBins[binIdx]++;
      }
    }

    final totalBins = List<int>.generate(24, (i) => normalBins[i] + anomalyBins[i]);
    final maxFreq = totalBins.reduce((a, b) => a > b ? a : b);

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoCard(),
          const SizedBox(height: 32),
          const Text('Login Time Frequency', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.textMain)),
          const SizedBox(height: 8),
          const Text('X-axis: Hour of day (0-24) | Y-axis: Frequency', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          const SizedBox(height: 24),
          
          // Chart Container
          Container(
            height: 300,
            padding: const EdgeInsets.only(right: 16, top: 16, bottom: 8),
            decoration: BoxDecoration(
              color: AppTheme.bgElevated.withOpacity(0.5),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border.withOpacity(0.5)),
            ),
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceAround,
                maxY: (maxFreq + 1).toDouble(),
                barTouchData: BarTouchData(
                  enabled: true,
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      return BarTooltipItem(
                        'Hour: ${group.x}\nSessions: ${rod.toY.toInt()}',
                        const TextStyle(color: AppTheme.textMain, fontWeight: FontWeight.bold),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  show: true,
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      getTitlesWidget: (value, meta) {
                        if (value % 4 == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Text('${value.toInt()}h', style: const TextStyle(color: AppTheme.textMuted, fontSize: 10)),
                          );
                        }
                        return const SizedBox();
                      },
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      getTitlesWidget: (value, meta) {
                        return Text(value.toInt().toString(), style: const TextStyle(color: AppTheme.textMuted, fontSize: 10));
                      },
                    ),
                  ),
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (value) => FlLine(color: AppTheme.border.withOpacity(0.2), strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                barGroups: List.generate(24, (i) {
                  return BarChartGroupData(
                    x: i,
                    barRods: [
                      if (normalBins[i] > 0)
                        BarChartRodData(
                          toY: normalBins[i].toDouble(),
                          color: AppTheme.primaryLight,
                          width: 8,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                          backDrawRodData: BackgroundBarChartRodData(
                            show: anomalyBins[i] == 0, // Only show background if it's the only rod
                            toY: (maxFreq + 1).toDouble(),
                            color: AppTheme.border.withOpacity(0.05),
                          ),
                        ),
                      if (anomalyBins[i] > 0)
                        BarChartRodData(
                          toY: anomalyBins[i].toDouble(),
                          color: AppTheme.danger,
                          width: 8,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                          backDrawRodData: BackgroundBarChartRodData(
                            show: normalBins[i] == 0,
                            toY: (maxFreq + 1).toDouble(),
                            color: AppTheme.border.withOpacity(0.05),
                          ),
                        ),
                    ],
                  );
                }),
              ),
            ),
          ),
          
          const SizedBox(height: 32),
          const Text('Learned Clusters', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.textMain)),
          const SizedBox(height: 12),
          _buildClustersList(totalBins),
          
          const SizedBox(height: 40),
          _buildLegend(),
        ],
      ),
    );
  }

  Widget _buildInfoCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppTheme.primary.withOpacity(0.2), Colors.transparent],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.primary.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.psychology, size: 40, color: AppTheme.primary),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Behavioral Baseline', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textMain)),
                const SizedBox(height: 4),
                Text('Trained on ${_allSessions.length} valid login sessions.', 
                  style: const TextStyle(fontSize: 13, color: AppTheme.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClustersList(List<int> bins) {
    List<Map<String, dynamic>> clusters = [];
    int? start;
    for (int i = 0; i < 25; i++) {
      int idx = i % 24;
      if (bins[idx] > 0) {
        start ??= i;
      } else {
        if (start != null) {
          clusters.add({'start': start % 24, 'end': (i - 1) % 24, 'count': i - start});
          start = null;
        }
      }
    }
    
    // Sort clusters by size
    clusters.sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));

    if (clusters.isEmpty) return const Text('Establishing baseline...', style: TextStyle(color: AppTheme.textMuted));

    return Column(
      children: clusters.take(3).map((c) {
        final startH = c['start'];
        final endH = c['end'];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.bgElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.border.withOpacity(0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.timer, color: AppTheme.primaryLight, size: 20),
              const SizedBox(width: 16),
              Text(
                '${startH.toString().padLeft(2, '0')}:00 - ${((endH + 1) % 24).toString().padLeft(2, '0')}:00',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.success.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('SAFE ZONE', style: TextStyle(color: AppTheme.success, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildLegend() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.bgElevated.withOpacity(0.3),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          _buildLegendItem(AppTheme.primaryLight, 'Normal Login Behavior'),
          const SizedBox(height: 12),
          _buildLegendItem(AppTheme.danger, 'Suspicious / OTP Verified'),
        ],
      ),
    );
  }
  Widget _buildLegendItem(Color color, String label) {
    return Row(
      children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 12),
        Text(label, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
      ],
    );
  }
}
