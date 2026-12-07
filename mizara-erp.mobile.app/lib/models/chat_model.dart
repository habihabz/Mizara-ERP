enum MessageSender { user, ai }

class TableColumn {
  final String field;
  final String header;

  TableColumn({required this.field, required this.header});

  factory TableColumn.fromJson(Map<String, dynamic> json) {
    return TableColumn(
      field: json['field']?.toString() ?? '',
      header: json['header']?.toString() ?? json['field']?.toString() ?? '',
    );
  }
}

class GraphDataPoint {
  final String label;
  final double value;
  final Map<String, dynamic> raw;

  GraphDataPoint({
    required this.label,
    required this.value,
    required this.raw,
  });

  factory GraphDataPoint.fromMap(Map<String, dynamic> map, String? xField, String? yField) {
    String lbl = '';
    if (xField != null && map.containsKey(xField)) {
      lbl = map[xField]?.toString() ?? '';
    } else if (map.containsKey('x')) {
      lbl = map['x']?.toString() ?? '';
    } else if (map.containsKey('label')) {
      lbl = map['label']?.toString() ?? '';
    } else if (map.isNotEmpty) {
      lbl = map.values.first?.toString() ?? '';
    }

    double val = 0.0;
    if (yField != null && map.containsKey(yField)) {
      val = _parseDouble(map[yField]);
    } else if (map.containsKey('y')) {
      val = _parseDouble(map['y']);
    } else if (map.containsKey('value')) {
      val = _parseDouble(map['value']);
    } else {
      for (final v in map.values) {
        if (v is num) {
          val = v.toDouble();
          break;
        }
      }
    }

    return GraphDataPoint(label: lbl, value: val, raw: map);
  }

  static double _parseDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().replaceAll(',', '')) ?? 0.0;
  }
}

class GraphConfig {
  final String type; // 'bar', 'line', 'pie'
  final String? xField;
  final String? yField;
  final List<GraphDataPoint> data;

  GraphConfig({
    required this.type,
    this.xField,
    this.yField,
    required this.data,
  });

  factory GraphConfig.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type']?.toString().toLowerCase() ?? 'bar';
    final x = json['xField']?.toString();
    final y = json['yField']?.toString();

    final rawList = json['data'] as List<dynamic>? ?? [];
    final points = <GraphDataPoint>[];

    for (final item in rawList) {
      if (item is Map<String, dynamic>) {
        points.add(GraphDataPoint.fromMap(item, x, y));
      }
    }

    return GraphConfig(
      type: typeStr,
      xField: x,
      yField: y,
      data: points,
    );
  }
}

class AiVisualConfig {
  final String view; // 'table', 'bar', 'line', 'pie'
  final List<TableColumn> columns;
  final List<Map<String, dynamic>> rows;
  final GraphConfig? graph;
  final double width;
  final double height;

  AiVisualConfig({
    required this.view,
    required this.columns,
    required this.rows,
    this.graph,
    this.width = 700,
    this.height = 500,
  });

  factory AiVisualConfig.fromJson(Map<String, dynamic> json) {
    final viewStr = (json['view']?.toString() ?? 'table').toLowerCase();

    // Parse Table
    final cols = <TableColumn>[];
    final rowsList = <Map<String, dynamic>>[];

    if (json['table'] != null && json['table'] is Map) {
      final tMap = json['table'] as Map<String, dynamic>;
      if (tMap['columns'] is List) {
        for (final c in tMap['columns']) {
          if (c is Map<String, dynamic>) {
            cols.add(TableColumn.fromJson(c));
          }
        }
      }
      if (tMap['data'] is List) {
        for (final r in tMap['data']) {
          if (r is Map<String, dynamic>) {
            rowsList.add(r);
          }
        }
      }
    }

    // Fallback columns from first row if columns list is empty
    if (cols.isEmpty && rowsList.isNotEmpty) {
      for (final key in rowsList.first.keys) {
        cols.add(TableColumn(field: key, header: key));
      }
    }

    // Parse Graph
    GraphConfig? graphCfg;
    if (json['graph'] != null && json['graph'] is Map) {
      graphCfg = GraphConfig.fromJson(json['graph'] as Map<String, dynamic>);
    }

    return AiVisualConfig(
      view: viewStr,
      columns: cols,
      rows: rowsList,
      graph: graphCfg,
      width: (json['width'] as num?)?.toDouble() ?? 700,
      height: (json['height'] as num?)?.toDouble() ?? 500,
    );
  }
}

class ChatMessage {
  final String id;
  final MessageSender sender;
  final String text;
  final String? sql;
  final String? genPrompt;
  final AiVisualConfig? aiVisual;
  final String? randomId;
  final int? ctId;
  final bool isSaved;
  final DateTime timestamp;
  final bool isLoading;
  final String? errorMessage;

  ChatMessage({
    required this.id,
    required this.sender,
    required this.text,
    this.sql,
    this.genPrompt,
    this.aiVisual,
    this.randomId,
    this.ctId,
    this.isSaved = false,
    DateTime? timestamp,
    this.isLoading = false,
    this.errorMessage,
  }) : timestamp = timestamp ?? DateTime.now();

  ChatMessage copyWith({
    String? id,
    MessageSender? sender,
    String? text,
    String? sql,
    String? genPrompt,
    AiVisualConfig? aiVisual,
    String? randomId,
    int? ctId,
    bool? isSaved,
    DateTime? timestamp,
    bool? isLoading,
    String? errorMessage,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      sender: sender ?? this.sender,
      text: text ?? this.text,
      sql: sql ?? this.sql,
      genPrompt: genPrompt ?? this.genPrompt,
      aiVisual: aiVisual ?? this.aiVisual,
      randomId: randomId ?? this.randomId,
      ctId: ctId ?? this.ctId,
      isSaved: isSaved ?? this.isSaved,
      timestamp: timestamp ?? this.timestamp,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class SavedChat {
  final int ctId;
  final String sessionId;
  final String question;
  final String response;
  final String sql;
  final String createdDate;

  SavedChat({
    required this.ctId,
    required this.sessionId,
    required this.question,
    required this.response,
    required this.sql,
    required this.createdDate,
  });

  factory SavedChat.fromJson(Map<String, dynamic> json) {
    return SavedChat(
      ctId: (json['ct_id'] ?? json['id'] ?? 0) is int
          ? (json['ct_id'] ?? json['id'] ?? 0)
          : int.tryParse('${json['ct_id'] ?? json['id']}') ?? 0,
      sessionId: json['ct_session_id']?.toString() ?? '',
      question: json['ct_question']?.toString() ?? '',
      response: json['ct_response']?.toString() ?? '',
      sql: json['ct_sql']?.toString() ?? '',
      createdDate: json['ct_cre_date']?.toString() ?? '',
    );
  }
}
