/// Works out the Rajasthan district for a typed "native place". Odoo only
/// stores the place name (`x_native_place`), so it is matched against the
/// district and town names below. Add a missing town to its district's list.
library;

/// District -> spellings of its own name, and its main towns.
const Map<String, (List<String>, List<String>)> _districts = {
  'Ajmer': (['ajmer'], ['kishangarh', 'madanganj', 'nasirabad', 'kekri', 'pushkar', 'sarwar']),
  'Alwar': (['alwar'], ['kherli', 'thanagazi']),
  'Balotra': (['balotra'], ['pachpadra', 'siwana', 'samdari']),
  'Banswara': (['banswara'], ['kushalgarh']),
  'Baran': (['baran'], ['anta', 'chhabra']),
  'Barmer': (['barmer'], ['sheo', 'baytu', 'chohtan', 'gudamalani', 'dhorimanna']),
  'Beawar': (['beawar'], ['jaitaran', 'masuda', 'bijainagar', 'badnor']),
  'Bharatpur': (['bharatpur'], ['bayana']),
  'Bhilwara': (['bhilwara'], ['gulabpura', 'asind', 'mandalgarh', 'jahazpur']),
  'Bikaner': (
    ['bikaner'],
    [
      'nokha', 'deshnok', 'dungargarh', 'lunkaransar', 'napasar', 'kolayat',
      'khajuwala', 'gangashahar', 'bhinasar'
    ]
  ),
  'Bundi': (['bundi'], ['nainwa', 'keshoraipatan']),
  'Chittorgarh': (
    ['chittorgarh', 'chittaurgarh', 'chittor'],
    ['nimbahera', 'kapasan', 'begun', 'rawatbhata']
  ),
  'Churu': (
    ['churu'],
    [
      'sardarshahar', 'sardar shahar', 'sujangarh', 'ratangarh', 'rajaldesar',
      'taranagar', 'bidasar', 'chhapar', 'sadulpur'
    ]
  ),
  'Dausa': (['dausa'], ['bandikui', 'lalsot']),
  'Deeg': (['deeg'], ['kumher', 'kaman']),
  'Dholpur': (['dholpur', 'dhaulpur'], ['rajakhera']),
  'Didwana-Kuchaman': (
    ['didwana', 'kuchaman'],
    ['ladnun', 'ladnu', 'makrana', 'parbatsar', 'nawa']
  ),
  'Dungarpur': (['dungarpur'], ['sagwara']),
  'Hanumangarh': (['hanumangarh'], ['nohar', 'bhadra', 'pilibanga', 'rawatsar']),
  'Jaipur': (
    ['jaipur'],
    ['chomu', 'sambhar', 'phulera', 'amer', 'chaksu', 'bagru', 'jobner', 'phagi', 'dudu']
  ),
  'Jaisalmer': (['jaisalmer', 'jaisalmir'], ['pokaran', 'pokhran']),
  'Jalore': (['jalore', 'jalor'], ['bhinmal', 'sanchore', 'ahore', 'raniwara', 'sayla']),
  'Jhalawar': (['jhalawar'], ['bhawani mandi', 'jhalrapatan']),
  'Jhunjhunu': (
    ['jhunjhunu', 'jhunjhunun', 'jhunjunu'],
    [
      'nawalgarh', 'chirawa', 'pilani', 'mandawa', 'khetri', 'surajgarh',
      'mukundgarh', 'bissau', 'udaipurwati'
    ]
  ),
  'Jodhpur': (
    ['jodhpur'],
    [
      'bilara', 'osian', 'osiyan', 'shergarh', 'bhopalgarh', 'luni', 'pipar',
      'mathania', 'balesar'
    ]
  ),
  'Karauli': (['karauli'], ['hindaun', 'todabhim']),
  'Khairthal-Tijara': (['khairthal', 'tijara'], ['bhiwadi', 'kishangarh bas']),
  'Kota': (['kota'], ['ramganj mandi', 'sangod', 'itawa']),
  'Kotputli-Behror': (['kotputli', 'behror'], ['bansur', 'neemrana', 'viratnagar']),
  'Nagaur': (
    ['nagaur', 'nagour', 'nagore'],
    ['merta', 'degana', 'jayal', 'khinvsar', 'kheenvsar', 'mundwa', 'riyan']
  ),
  'Pali': (
    ['pali'],
    [
      'sojat', 'sumerpur', 'bali', 'marwar junction', 'desuri', 'falna',
      'takhatgarh', 'sadri', 'rohat'
    ]
  ),
  'Phalodi': (['phalodi'], ['lohawat']),
  'Pratapgarh': (['pratapgarh'], ['chhoti sadri']),
  'Rajsamand': (['rajsamand'], ['nathdwara', 'kankroli', 'amet', 'deogarh', 'railmagra']),
  'Salumbar': (['salumbar'], []),
  'Sawai Madhopur': (['sawai madhopur', 'sawaimadhopur'], ['gangapur city']),
  'Sikar': (
    ['sikar'],
    [
      'laxmangarh', 'lachhmangarh', 'danta ramgarh', 'neem ka thana',
      'sri madhopur', 'shrimadhopur', 'khandela', 'losal', 'reengus'
    ]
  ),
  'Sirohi': (['sirohi'], ['abu road', 'mount abu', 'sheoganj', 'pindwara', 'reodar']),
  'Sri Ganganagar': (
    ['ganganagar', 'sriganganagar', 'shriganganagar'],
    ['suratgarh', 'anupgarh', 'raisinghnagar', 'sadulshahar']
  ),
  'Tonk': (['tonk'], ['malpura', 'niwai', 'deoli', 'todaraisingh']),
  'Udaipur': (['udaipur'], ['bhinder', 'vallabhnagar', 'kherwara', 'mavli', 'fatehnagar']),
};

/// (name, district), longest name first so "chhoti sadri" wins over "sadri".
List<(String, String)> _keys(bool towns) => [
      for (final d in _districts.entries)
        for (final name in towns ? d.value.$2 : d.value.$1) (name, d.key)
    ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));

final List<(String, String)> _townKeys = _keys(true);
final List<(String, String)> _districtKeys = _keys(false);

/// The district for [place], or null if no known name appears in it. A town
/// is checked before a district name, so "Ladnun, Nagaur" goes to the
/// district Ladnun is in today.
String? rajasthanDistrict(String place) {
  final words = ' ${place.toLowerCase().replaceAll(RegExp(r'[^a-z]+'), ' ').trim()} ';
  for (final (name, district) in [..._townKeys, ..._districtKeys]) {
    if (words.contains(' $name ')) return district;
  }
  return null;
}
