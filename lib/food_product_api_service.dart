import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class FoodProductApiService {
  static const Duration _timeout = Duration(seconds: 10);

  static const Map<String, String> _headers = {
    'User-Agent': 'PackSureAI/1.0 (Flutter mobile app; food safety screening)',
    'Accept': 'application/json',
  };

  /// Main entry point for looking up a product by barcode across multiple databases.
  static Future<Map<String, dynamic>?> lookupBarcode(
    String barcode, {
    String language = 'English',
    String usdaApiKey = '',
  }) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;

    final candidates = _generateBarcodeCandidates(code);
    debugPrint('Barcode candidates to try: $candidates');

    Map<String, dynamic>? foundProduct;
    String? matchedCandidate;

    // Phase 1: Try Open Food Facts & Open Facts Family (Food, Beauty, Products, Pet Food, Regional Nodes)
    for (final candidate in candidates) {
      foundProduct = await _lookupOpenFoodFactsFamily(candidate, language);
      if (foundProduct != null) {
        matchedCandidate = candidate;
        debugPrint('Product found on Open Food Facts Family for $candidate');
        break;
      }
    }

    // Phase 2: Try Open Food Facts Advanced Search API
    if (foundProduct == null) {
      for (final candidate in candidates) {
        foundProduct = await _lookupOpenFoodFactsSearch(candidate);
        if (foundProduct != null) {
          matchedCandidate = candidate;
          debugPrint('Product found on Open Food Facts Search for $candidate');
          break;
        }
      }
    }

    // Phase 3: Try FoodRepo API (Swiss & European Food Database)
    if (foundProduct == null) {
      for (final candidate in candidates) {
        foundProduct = await _lookupFoodRepo(candidate);
        if (foundProduct != null) {
          matchedCandidate = candidate;
          debugPrint('Product found on FoodRepo for $candidate');
          break;
        }
      }
    }

    // Phase 4: Try UPCitemdb Lookup API
    if (foundProduct == null) {
      for (final candidate in candidates) {
        foundProduct = await _lookupUpcItemDb(candidate);
        if (foundProduct != null) {
          matchedCandidate = candidate;
          debugPrint('Product found on UPCitemdb Lookup for $candidate');
          break;
        }
      }
    }

    // Phase 5: Try UPCitemdb Search API Fallback
    if (foundProduct == null) {
      for (final candidate in candidates) {
        foundProduct = await _lookupUpcItemDbSearch(candidate);
        if (foundProduct != null) {
          matchedCandidate = candidate;
          debugPrint('Product found on UPCitemdb Search for $candidate');
          break;
        }
      }
    }

    // Phase 6: Try USDA FoodData Central Direct Barcode Search
    if (foundProduct == null && usdaApiKey.isNotEmpty) {
      for (final candidate in candidates) {
        foundProduct = await _lookupUsdaDirect(candidate, usdaApiKey);
        if (foundProduct != null) {
          matchedCandidate = candidate;
          debugPrint('Product found on USDA for $candidate');
          break;
        }
      }
    }

    // Phase 7: Try EANData Open GTIN Database
    if (foundProduct == null) {
      for (final candidate in candidates) {
        foundProduct = await _lookupEanData(candidate);
        if (foundProduct != null) {
          matchedCandidate = candidate;
          debugPrint('Product found on EANData for $candidate');
          break;
        }
      }
    }

    if (foundProduct == null) {
      debugPrint('Product not found in any available barcode database.');
      return null;
    }

    // Phase 8: Fill missing fields (secondary enrichment lookups across secondary databases)
    final name = _str(foundProduct['product_name']);
    final brand = _str(foundProduct['brands']);
    final image = _str(foundProduct['image_front_url']);
    final ingredients = _str(foundProduct['ingredients_text']);

    final isPartial = name.isEmpty || brand.isEmpty || image.isEmpty || ingredients.isEmpty;

    if (isPartial) {
      for (final candidate in candidates) {
        final secondary = await _lookupUpcItemDb(candidate) ?? await _lookupFoodRepo(candidate);
        if (secondary != null) {
          _mergeMissingFields(foundProduct, secondary);
          break;
        }
      }
    }

    // Phase 9: Supplementary USDA Nutrition lookup by product name / barcode
    if (usdaApiKey.isNotEmpty) {
      final productName = _str(foundProduct['product_name']);
      if (productName.isNotEmpty) {
        final usdaData = await _lookupUsdaNutrition(
          productName,
          brand: _str(foundProduct['brands']),
          barcode: matchedCandidate ?? code,
          apiKey: usdaApiKey,
        );
        if (usdaData != null) {
          foundProduct['usda_nutrition'] = usdaData;
        }
      }
    }

    return foundProduct;
  }

  /// Generates barcode variants (UPC-A, EAN-13, EAN-8, GTIN-14, stripped zeros, UPC-E expanded).
  static List<String> _generateBarcodeCandidates(String originalCode) {
    final clean = originalCode.trim().replaceAll(RegExp(r'\D'), '');
    if (clean.isEmpty) return [originalCode.trim()];

    final candidates = <String>{clean, originalCode.trim()};

    // Strip leading zeros
    final stripped = clean.replaceFirst(RegExp(r'^0+'), '');
    if (stripped.isNotEmpty) {
      candidates.add(stripped);
    }

    // 12-digit UPC-A <-> 13-digit EAN-13
    if (clean.length == 12) {
      candidates.add('0$clean');
    } else if (clean.length == 13 && clean.startsWith('0')) {
      candidates.add(clean.substring(1));
    }

    // GTIN-14 padding
    if (clean.length < 14) {
      candidates.add(clean.padLeft(14, '0'));
    }

    // Expand 8-digit UPC-E to 12-digit UPC-A
    if (clean.length == 8 && (clean.startsWith('0') || clean.startsWith('1'))) {
      final expanded = _expandUpcE(clean);
      if (expanded != null) {
        candidates.add(expanded);
        candidates.add('0$expanded');
      }
    }

    return candidates.toList();
  }

  /// Converts an 8-digit UPC-E barcode to a 12-digit UPC-A barcode.
  static String? _expandUpcE(String upcE) {
    if (upcE.length != 8) return null;
    final system = upcE[0];
    final body = upcE.substring(1, 7);
    final check = upcE[7];

    final d1 = body[0];
    final d2 = body[1];
    final d3 = body[2];
    final d4 = body[3];
    final d5 = body[4];
    final d6 = body[5];

    String manufacturer;
    String itemNumber;

    switch (d6) {
      case '0':
      case '1':
      case '2':
        manufacturer = '$d1$d2${d6}00';
        itemNumber = '00$d3$d4$d5';
        break;
      case '3':
        manufacturer = '$d1$d2${d3}00';
        itemNumber = '000$d4$d5';
        break;
      case '4':
        manufacturer = '$d1$d2$d3${d4}0';
        itemNumber = '0000$d5';
        break;
      default:
        manufacturer = '$d1$d2$d3$d4$d5';
        itemNumber = '0000$d6';
        break;
    }

    return '$system$manufacturer$itemNumber$check';
  }

  /// Queries Open Food Facts, Open Beauty Facts, Open Products Facts, Open Pet Food Facts, and regional nodes.
  static Future<Map<String, dynamic>?> _lookupOpenFoodFactsFamily(
    String barcode,
    String language,
  ) async {
    final lc = language == 'Bengali'
        ? 'bn'
        : language == 'Hindi'
            ? 'hi'
            : 'en';

    const fields =
        'code,product_name,product_name_en,brands,brands_tags,'
        'quantity,product_quantity,product_quantity_unit,'
        'ingredients_text,ingredients_text_en,'
        'allergens,allergens_en,nutrition_grades,nutrition_data,'
        'nutriments,categories,labels,packaging,serving_size,'
        'manufacturing_places,origins,stores,food_groups,'
        'additives_n,additives_tags,ingredients_analysis_tags,'
        'image_front_url,nutriscore_data,ecoscore_grade';

    final hosts = [
      'world.openfoodfacts.org',
      'in.openfoodfacts.org',
      'us.openfoodfacts.org',
      'uk.openfoodfacts.org',
      'fr.openfoodfacts.org',
      'de.openfoodfacts.org',
      'world.openbeautyfacts.org',
      'world.openproductsfacts.org',
      'world.openpetfoodfacts.org',
    ];

    for (final host in hosts) {
      for (final version in [3, 2, 0]) {
        try {
          final path = version == 3
              ? '/api/v3/product/$barcode.json'
              : version == 2
                  ? '/api/v2/product/$barcode'
                  : '/api/v0/product/$barcode.json';

          final uri = Uri.https(host, path, {
            'fields': fields,
            'product_type': 'all',
            'cc': 'IN',
            'lc': lc,
          });

          final response = await http.get(uri, headers: _headers).timeout(_timeout);
          if (response.statusCode != 200) continue;

          final decoded = jsonDecode(response.body);
          if (decoded is! Map) continue;

          final data = Map<String, dynamic>.from(decoded);
          final rawProduct = data['product'];

          if (rawProduct is Map && rawProduct.isNotEmpty) {
            final product = Map<String, dynamic>.from(rawProduct);
            final status = data['status'];
            if (status != 0 && status != 'failure') {
              product['data_source'] = host;
              return product;
            }
          }
        } catch (_) {}
      }
    }

    // Try CGI search fallback on Open Food Facts
    try {
      final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
        'code': barcode,
        'json': 'true',
        'fields': fields,
      });

      final response = await http.get(uri, headers: _headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['products'] is List) {
          final products = decoded['products'] as List;
          if (products.isNotEmpty && products.first is Map) {
            final product = Map<String, dynamic>.from(products.first);
            product['data_source'] = 'Open Food Facts Search';
            return product;
          }
        }
      }
    } catch (_) {}

    return null;
  }

  /// Queries Open Food Facts Advanced Search API.
  static Future<Map<String, dynamic>?> _lookupOpenFoodFactsSearch(String barcode) async {
    try {
      final uri = Uri.https('world.openfoodfacts.org', '/api/v2/search', {
        'code': barcode,
        'fields':
            'code,product_name,product_name_en,brands,quantity,ingredients_text,ingredients_text_en,allergens,allergens_en,nutrition_grades,nutriments,image_front_url',
      });

      final response = await http.get(uri, headers: _headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['products'] is List) {
          final list = decoded['products'] as List;
          if (list.isNotEmpty && list.first is Map) {
            final product = Map<String, dynamic>.from(list.first);
            if (_str(product['product_name']).isNotEmpty || _str(product['brands']).isNotEmpty) {
              product['data_source'] = 'Open Food Facts Search API';
              return product;
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Queries FoodRepo API (Swiss & European Food Repo).
  static Future<Map<String, dynamic>?> _lookupFoodRepo(String barcode) async {
    final uri = Uri.https('www.foodrepo.org', '/api/v3/products', {
      'barcodes': barcode,
    });

    try {
      final response = await http.get(uri, headers: _headers).timeout(_timeout);
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;

      final dataList = decoded['data'];
      if (dataList is! List || dataList.isEmpty) return null;

      final item = dataList.first;
      if (item is! Map) return null;

      final nameMap = item['name_translations'];
      String productName = '';
      if (nameMap is Map) {
        productName = nameMap['en'] ?? nameMap['de'] ?? nameMap['fr'] ?? nameMap.values.firstOrNull ?? '';
      }

      final ingMap = item['ingredients_translations'];
      String ingredients = '';
      if (ingMap is Map) {
        ingredients = ingMap['en'] ?? ingMap['de'] ?? ingMap['fr'] ?? ingMap.values.firstOrNull ?? '';
      }

      final images = item['images'];
      String? imageUrl;
      if (images is List && images.isNotEmpty) {
        final img = images.first;
        if (img is Map && img['medium'] != null) {
          imageUrl = img['medium'].toString();
        }
      }

      return {
        'product_name': productName,
        'brands': item['display_name'] ?? item['brand_name'],
        'ingredients_text': ingredients,
        'image_front_url': imageUrl,
        'quantity': item['quantity_str'],
        'data_source': 'FoodRepo Database',
        'barcode': barcode,
      };
    } catch (_) {
      return null;
    }
  }

  /// Queries UPCitemdb.
  static Future<Map<String, dynamic>?> _lookupUpcItemDb(String barcode) async {
    final uri = Uri.https('api.upcitemdb.com', '/prod/trial/lookup', {
      'upc': barcode,
    });

    try {
      final response = await http.get(uri, headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      }).timeout(_timeout);

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;

      final items = decoded['items'];
      if (items is! List || items.isEmpty) return null;

      final item = items.first;
      if (item is! Map) return null;

      final images = item['images'];
      String? imageUrl;
      if (images is List && images.isNotEmpty) {
        final firstImage = images.first;
        if (firstImage is String && firstImage.startsWith('http')) {
          imageUrl = firstImage;
        }
      }

      final product = <String, dynamic>{
        'product_name': item['title'],
        'brands': item['brand'],
        'categories': item['category'],
        'image_front_url': imageUrl,
        'quantity': item['weight'],
        'description': item['description'],
        'manufacturer': item['manufacturer'],
        'model': item['model'],
        'barcode': barcode,
        'data_source': 'UPCitemdb Database',
      };

      final name = _str(product['product_name']);
      final brand = _str(product['brands']);
      if (name.isEmpty && brand.isEmpty) return null;

      return product;
    } catch (_) {
      return null;
    }
  }

  /// Queries UPCitemdb Search API Fallback.
  static Future<Map<String, dynamic>?> _lookupUpcItemDbSearch(String barcode) async {
    try {
      final uri = Uri.https('api.upcitemdb.com', '/prod/trial/search', {
        's': barcode,
      });

      final response = await http.get(uri, headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      }).timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['items'] is List) {
          final items = decoded['items'] as List;
          if (items.isNotEmpty && items.first is Map) {
            final item = items.first as Map;
            final title = _str(item['title']);
            final brand = _str(item['brand']);
            if (title.isNotEmpty || brand.isNotEmpty) {
              return {
                'product_name': title,
                'brands': brand,
                'category': item['category'],
                'description': item['description'],
                'manufacturer': item['manufacturer'],
                'data_source': 'UPCitemdb Search API',
                'barcode': barcode,
              };
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Queries USDA Direct Barcode Search.
  static Future<Map<String, dynamic>?> _lookupUsdaDirect(
    String barcode,
    String apiKey,
  ) async {
    final uri = Uri.https('api.nal.usda.gov', '/fdc/v1/foods/search', {
      'api_key': apiKey,
      'query': barcode,
      'dataType': 'Branded',
      'pageSize': '10',
    });

    try {
      final response = await http.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;

      final foods = decoded['foods'];
      if (foods is! List || foods.isEmpty) return null;

      final food = foods.first;
      if (food is! Map) return null;

      final description = _str(food['description']);
      final brandOwner = _str(food['brandOwner']);
      final ingredients = _str(food['ingredients']);

      if (description.isEmpty) return null;

      return {
        'product_name': description,
        'brands': brandOwner,
        'ingredients_text': ingredients,
        'data_source': 'USDA FoodData Central',
        'barcode': barcode,
      };
    } catch (_) {
      return null;
    }
  }

  /// Queries EANData Open GTIN Database.
  static Future<Map<String, dynamic>?> _lookupEanData(String barcode) async {
    try {
      final uri = Uri.https('eandata.com', '/feed/', {
        'v': '3',
        'keycode': '0000000000',
        'mode': 'json',
        'find': barcode,
      });

      final response = await http.get(uri, headers: _headers).timeout(_timeout);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['product'] is Map) {
          final prod = decoded['product'] as Map;
          final attrs = prod['attributes'];
          if (attrs is Map) {
            final title = _str(attrs['product']);
            final description = _str(attrs['description']);
            final category = _str(attrs['category']);
            if (title.isNotEmpty) {
              return {
                'product_name': title,
                'description': description,
                'categories': category,
                'data_source': 'EANData Open Database',
                'barcode': barcode,
              };
            }
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Retrieves USDA Nutrition information.
  static Future<Map<String, dynamic>?> _lookupUsdaNutrition(
    String productName, {
    String? brand,
    String? barcode,
    required String apiKey,
  }) async {
    final cleanName = productName.trim();
    final cleanBrand = brand?.trim() ?? '';
    final cleanBarcode = barcode?.replaceAll(RegExp(r'\D'), '') ?? '';

    String normalize(String v) => v.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');

    final queries = <String>{
      if (cleanBarcode.isNotEmpty) cleanBarcode,
      if (cleanName.isNotEmpty && cleanBrand.isNotEmpty) '$cleanBrand $cleanName',
      if (cleanName.isNotEmpty) cleanName,
    }.toList();

    for (var i = 0; i < queries.length; i++) {
      final query = queries[i];
      final isBarcode = cleanBarcode.isNotEmpty && i == 0;

      final uri = Uri.https('api.nal.usda.gov', '/fdc/v1/foods/search', {
        'api_key': apiKey,
        'query': query,
        'dataType': 'Branded',
        'pageSize': '25',
      });

      try {
        final response = await http.get(uri).timeout(_timeout);
        if (response.statusCode != 200) continue;

        final decoded = jsonDecode(response.body);
        if (decoded is! Map) continue;

        final foods = decoded['foods'];
        if (foods is! List || foods.isEmpty) continue;

        for (final rawFood in foods) {
          if (rawFood is! Map) continue;
          final food = Map<String, dynamic>.from(rawFood);

          final description = _str(food['description']);
          final brandOwner = _str(food['brandOwner']);
          final gtinUpc = _str(food['gtinUpc']);

          if (description.isEmpty) continue;

          if (isBarcode) {
            if (gtinUpc.isEmpty || normalize(gtinUpc) != normalize(cleanBarcode)) {
              continue;
            }
          }

          final rawNutrients = food['foodNutrients'];
          if (rawNutrients is! List || rawNutrients.isEmpty) continue;

          final nutrientValues = <String, dynamic>{};
          for (final item in rawNutrients) {
            if (item is! Map) continue;
            final nutrientName = _str(item['nutrientName']).toLowerCase();
            final value = item['value'];
            final unit = _str(item['unitName']);

            if (value == null) continue;

            if (nutrientName.contains('energy')) {
              nutrientValues.putIfAbsent('Energy', () => '$value $unit');
            } else if (nutrientName == 'protein') {
              nutrientValues['Protein'] = '$value $unit';
            } else if (nutrientName == 'total lipid (fat)') {
              nutrientValues['Fat'] = '$value $unit';
            } else if (nutrientName == 'carbohydrate, by difference') {
              nutrientValues['Carbohydrates'] = '$value $unit';
            } else if (nutrientName == 'sugars, total including nlea') {
              nutrientValues['Sugars'] = '$value $unit';
            } else if (nutrientName == 'sodium, na') {
              nutrientValues['Sodium'] = '$value $unit';
            }
          }

          if (nutrientValues.isEmpty) continue;

          return {
            'description': description,
            'brandOwner': brandOwner,
            'fdcId': food['fdcId'],
            'gtinUpc': gtinUpc,
            'nutrients': nutrientValues,
            'source': 'USDA FoodData Central',
          };
        }
      } catch (_) {}
    }
    return null;
  }

  static void _mergeMissingFields(
    Map<String, dynamic> target,
    Map<String, dynamic> source,
  ) {
    for (final entry in source.entries) {
      if (entry.value == null) continue;
      final existing = target[entry.key];
      if (existing == null || (existing is String && existing.trim().isEmpty)) {
        target[entry.key] = entry.value;
      }
    }
  }

  static String _str(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }
}
