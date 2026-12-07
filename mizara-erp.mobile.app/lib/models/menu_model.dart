class MenuWrapper {
  final int id;
  final String name;
  final String link;
  final String type;
  final String icon;
  final List<MenuItemModel> items;

  MenuWrapper({
    this.id = 0,
    this.name = '',
    this.link = '',
    this.type = '',
    this.icon = '',
    this.items = const [],
  });

  factory MenuWrapper.fromJson(Map<String, dynamic> json) {
    var rawItems = json['m_menu_items'] as List? ?? [];
    List<MenuItemModel> parsedItems =
        rawItems.map((e) => MenuItemModel.fromJson(e)).toList();

    return MenuWrapper(
      id: json['m_id'] is int ? json['m_id'] : int.tryParse('${json['m_id']}') ?? 0,
      name: json['m_name']?.toString() ?? '',
      link: json['m_link']?.toString() ?? '',
      type: json['m_type']?.toString() ?? '',
      icon: json['m_fa_icon']?.toString() ?? '',
      items: parsedItems,
    );
  }
}

class MenuItemModel {
  final int id;
  final String name;
  final String link;
  final String icon;

  MenuItemModel({
    this.id = 0,
    this.name = '',
    this.link = '',
    this.icon = '',
  });

  factory MenuItemModel.fromJson(Map<String, dynamic> json) {
    return MenuItemModel(
      id: json['m_id'] is int ? json['m_id'] : int.tryParse('${json['m_id']}') ?? 0,
      name: json['m_name']?.toString() ?? '',
      link: json['m_link']?.toString() ?? '',
      icon: json['m_fa_icon']?.toString() ?? '',
    );
  }
}
