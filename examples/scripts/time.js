// Watson script: `time` gives the time now in a city, or in several.
//
// Words: part of a city's name, such as `york` or `tok`; none lists
// them all. Add your own to CITIES below, with its IANA time zone.
const CITIES = {
  London: 'Europe/London',
  Paris: 'Europe/Paris',
  Berlin: 'Europe/Berlin',
  'New York': 'America/New_York',
  Chicago: 'America/Chicago',
  Denver: 'America/Denver',
  'Los Angeles': 'America/Los_Angeles',
  'São Paulo': 'America/Sao_Paulo',
  Johannesburg: 'Africa/Johannesburg',
  Dubai: 'Asia/Dubai',
  Mumbai: 'Asia/Kolkata',
  Singapore: 'Asia/Singapore',
  Tokyo: 'Asia/Tokyo',
  Sydney: 'Australia/Sydney',
  Auckland: 'Pacific/Auckland',
};

const words = (process.env.WATSON_QUERY || '').trim().toLowerCase();
const now = new Date();
const items = Object.entries(CITIES)
  .filter(([city]) => city.toLowerCase().includes(words))
  .map(([city, zone]) => {
    const time = now.toLocaleTimeString('en-GB', {
      timeZone: zone,
      hour: '2-digit',
      minute: '2-digit',
    });
    const day = now.toLocaleDateString('en-GB', {
      timeZone: zone,
      weekday: 'long',
      day: 'numeric',
      month: 'long',
    });
    return {
      title: `${city}: ${time}`,
      subtitle: day,
      icon: '🕒',
      actions: [{ type: 'copy_clipboard', content: `${time} in ${city}` }],
    };
  });
process.stdout.write(JSON.stringify({ version: 2, items }));
