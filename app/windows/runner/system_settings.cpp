#include "system_settings.h"

#include <windows.h>
#include <endpointvolume.h>
#include <highlevelmonitorconfigurationapi.h>
#include <mmdeviceapi.h>
#include <physicalmonitorenumerationapi.h>
#include <wbemidl.h>
#include <wrl/client.h>

#include <algorithm>
#include <optional>
#include <string>
#include <vector>

#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

// What the Sound settings themselves use to choose the output. Not
// documented, but unchanged since Windows Vista, and the only way there
// is. Only SetDefaultEndpoint is called; the rest hold its place.
MIDL_INTERFACE("f8679f50-850a-41cf-9c72-430f290290c8")
IPolicyConfig : public IUnknown {
 public:
  virtual HRESULT STDMETHODCALLTYPE GetMixFormat(PCWSTR, void**) = 0;
  virtual HRESULT STDMETHODCALLTYPE GetDeviceFormat(PCWSTR, INT, void**) = 0;
  virtual HRESULT STDMETHODCALLTYPE ResetDeviceFormat(PCWSTR) = 0;
  virtual HRESULT STDMETHODCALLTYPE SetDeviceFormat(PCWSTR, void*, void*) = 0;
  virtual HRESULT STDMETHODCALLTYPE GetProcessingPeriod(PCWSTR, INT, PINT64,
                                                        PINT64) = 0;
  virtual HRESULT STDMETHODCALLTYPE SetProcessingPeriod(PCWSTR, PINT64) = 0;
  virtual HRESULT STDMETHODCALLTYPE GetShareMode(PCWSTR, void*) = 0;
  virtual HRESULT STDMETHODCALLTYPE SetShareMode(PCWSTR, void*) = 0;
  virtual HRESULT STDMETHODCALLTYPE GetPropertyValue(PCWSTR,
                                                     const PROPERTYKEY&,
                                                     PROPVARIANT*) = 0;
  virtual HRESULT STDMETHODCALLTYPE SetPropertyValue(PCWSTR,
                                                     const PROPERTYKEY&,
                                                     PROPVARIANT*) = 0;
  virtual HRESULT STDMETHODCALLTYPE SetDefaultEndpoint(PCWSTR, ERole) = 0;
  virtual HRESULT STDMETHODCALLTYPE SetEndpointVisibility(PCWSTR, INT) = 0;
};

const CLSID kPolicyConfigClient = {
    0x870af99c,
    0x171d,
    0x4f9e,
    {0xaf, 0x0d, 0xe6, 0x3d, 0xf4, 0x0c, 0x2b, 0xc9}};

// PKEY_Device_FriendlyName, defined here: the header that has it
// declares it only.
const PROPERTYKEY kFriendlyName = {
    {0xa45c254e, 0xdf1c, 0x4efd, {0x80, 0x20, 0x67, 0xd1, 0x46, 0xa8, 0x50, 0xe0}},
    14};

std::wstring Wide(const std::string& utf8) {
  const int length = static_cast<int>(utf8.size());
  const int size =
      MultiByteToWideChar(CP_UTF8, 0, utf8.data(), length, nullptr, 0);
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), length, wide.data(), size);
  return wide;
}

ComPtr<IMMDeviceEnumerator> Devices() {
  ComPtr<IMMDeviceEnumerator> devices;
  CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                   IID_PPV_ARGS(&devices));
  return devices;
}

// The volume of where sound plays now.
ComPtr<IAudioEndpointVolume> Volume() {
  ComPtr<IAudioEndpointVolume> volume;
  ComPtr<IMMDeviceEnumerator> devices = Devices();
  ComPtr<IMMDevice> device;
  if (!devices ||
      FAILED(devices->GetDefaultAudioEndpoint(eRender, eConsole, &device)) ||
      FAILED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL,
                              nullptr, &volume))) {
    return nullptr;
  }
  return volume;
}

std::optional<int> GetVolume() {
  ComPtr<IAudioEndpointVolume> volume = Volume();
  float level = 0;
  if (!volume || FAILED(volume->GetMasterVolumeLevelScalar(&level))) {
    return std::nullopt;
  }
  return static_cast<int>(level * 100 + 0.5f);
}

void SetVolume(int percent) {
  ComPtr<IAudioEndpointVolume> volume = Volume();
  if (!volume) return;
  volume->SetMasterVolumeLevelScalar(percent / 100.0f, nullptr);
  volume->SetMute(FALSE, nullptr);
}

void SetMuted(bool muted) {
  ComPtr<IAudioEndpointVolume> volume = Volume();
  if (volume) volume->SetMute(muted ? TRUE : FALSE, nullptr);
}

std::string IdOf(IMMDevice* device) {
  LPWSTR id = nullptr;
  if (FAILED(device->GetId(&id))) return "";
  std::string said = Utf8FromUtf16(id);
  CoTaskMemFree(id);
  return said;
}

// Each output that is plugged in and turned on, by the name the Sound
// settings show.
EncodableList Outputs() {
  EncodableList outputs;
  ComPtr<IMMDeviceEnumerator> devices = Devices();
  ComPtr<IMMDeviceCollection> all;
  if (!devices || FAILED(devices->EnumAudioEndpoints(
                      eRender, DEVICE_STATE_ACTIVE, &all))) {
    return outputs;
  }
  std::string in_use;
  ComPtr<IMMDevice> current;
  if (SUCCEEDED(devices->GetDefaultAudioEndpoint(eRender, eConsole, &current))) {
    in_use = IdOf(current.Get());
  }
  UINT count = 0;
  all->GetCount(&count);
  for (UINT i = 0; i < count; i++) {
    ComPtr<IMMDevice> device;
    ComPtr<IPropertyStore> properties;
    if (FAILED(all->Item(i, &device)) ||
        FAILED(device->OpenPropertyStore(STGM_READ, &properties))) {
      continue;
    }
    PROPVARIANT name;
    PropVariantInit(&name);
    if (SUCCEEDED(properties->GetValue(kFriendlyName, &name)) &&
        name.vt == VT_LPWSTR) {
      const std::string id = IdOf(device.Get());
      if (!id.empty()) {
        outputs.push_back(EncodableValue(EncodableMap{
            {EncodableValue("id"), EncodableValue(id)},
            {EncodableValue("name"), EncodableValue(Utf8FromUtf16(name.pwszVal))},
            {EncodableValue("inUse"), EncodableValue(id == in_use)},
        }));
      }
    }
    PropVariantClear(&name);
  }
  return outputs;
}

// For everything: apps, the system's own sounds and calls, as the quick
// settings on the taskbar choose it.
void UseOutput(const std::string& id) {
  ComPtr<IPolicyConfig> policy;
  if (FAILED(CoCreateInstance(kPolicyConfigClient, nullptr, CLSCTX_ALL,
                              __uuidof(IPolicyConfig), &policy))) {
    return;
  }
  const std::wstring wide = Wide(id);
  for (ERole role : {eConsole, eMultimedia, eCommunications}) {
    policy->SetDefaultEndpoint(wide.c_str(), role);
  }
}

// The longest WMI is waited on for one answer, so a stuck WMI service
// costs a moment, not Watson.
constexpr long kWmiWait = 2000;

// A laptop's own screen, which Windows sets through WMI.
ComPtr<IWbemServices> Wmi() {
  ComPtr<IWbemLocator> locator;
  ComPtr<IWbemServices> services;
  if (FAILED(CoCreateInstance(CLSID_WbemLocator, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&locator)))) {
    return nullptr;
  }
  BSTR space = SysAllocString(L"ROOT\\WMI");
  const HRESULT connected = locator->ConnectServer(
      space, nullptr, nullptr, nullptr, WBEM_FLAG_CONNECT_USE_MAX_WAIT,
      nullptr, nullptr, &services);
  SysFreeString(space);
  if (FAILED(connected) ||
      FAILED(CoSetProxyBlanket(services.Get(), RPC_C_AUTHN_WINNT,
                               RPC_C_AUTHZ_NONE, nullptr,
                               RPC_C_AUTHN_LEVEL_CALL,
                               RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                               EOAC_NONE))) {
    return nullptr;
  }
  return services;
}

// The first object [query] finds.
ComPtr<IWbemClassObject> First(IWbemServices* services, const wchar_t* query) {
  BSTR language = SysAllocString(L"WQL");
  BSTR text = SysAllocString(query);
  ComPtr<IEnumWbemClassObject> found;
  const HRESULT asked = services->ExecQuery(
      language, text, WBEM_FLAG_FORWARD_ONLY | WBEM_FLAG_RETURN_IMMEDIATELY,
      nullptr, &found);
  SysFreeString(language);
  SysFreeString(text);
  ComPtr<IWbemClassObject> object;
  ULONG count = 0;
  if (FAILED(asked) ||
      found->Next(kWmiWait, 1, &object, &count) != WBEM_S_NO_ERROR ||
      count == 0) {
    return nullptr;
  }
  return object;
}

std::optional<int> GetBuiltInBrightness() {
  ComPtr<IWbemServices> services = Wmi();
  if (!services) return std::nullopt;
  ComPtr<IWbemClassObject> screen = First(
      services.Get(),
      L"SELECT CurrentBrightness FROM WmiMonitorBrightness WHERE Active=TRUE");
  VARIANT level;
  VariantInit(&level);
  if (!screen || FAILED(screen->Get(L"CurrentBrightness", 0, &level, nullptr,
                                    nullptr))) {
    return std::nullopt;
  }
  std::optional<int> percent;
  if (level.vt == VT_UI1) percent = level.bVal;
  if (level.vt == VT_I4) percent = level.lVal;
  VariantClear(&level);
  return percent;
}

void SetBuiltInBrightness(int percent) {
  ComPtr<IWbemServices> services = Wmi();
  if (!services) return;
  ComPtr<IWbemClassObject> screen =
      First(services.Get(),
            L"SELECT * FROM WmiMonitorBrightnessMethods WHERE Active=TRUE");
  if (!screen) return;
  VARIANT path;
  VariantInit(&path);
  if (FAILED(screen->Get(L"__PATH", 0, &path, nullptr, nullptr)) ||
      path.vt != VT_BSTR) {
    return;
  }
  BSTR kind = SysAllocString(L"WmiMonitorBrightnessMethods");
  BSTR method = SysAllocString(L"WmiSetBrightness");
  ComPtr<IWbemClassObject> methods;
  ComPtr<IWbemClassObject> takes;
  ComPtr<IWbemClassObject> given;
  if (SUCCEEDED(services->GetObject(kind, 0, nullptr, &methods, nullptr)) &&
      SUCCEEDED(methods->GetMethod(method, 0, &takes, nullptr)) &&
      SUCCEEDED(takes->SpawnInstance(0, &given))) {
    VARIANT timeout;
    VariantInit(&timeout);
    timeout.vt = VT_I4;
    timeout.lVal = 0;
    VARIANT level;
    VariantInit(&level);
    level.vt = VT_UI1;
    level.bVal = static_cast<BYTE>(percent);
    given->Put(L"Timeout", 0, &timeout, 0);
    given->Put(L"Brightness", 0, &level, 0);
    // Asked to answer at once, then waited on for no longer than the
    // rest.
    ComPtr<IWbemCallResult> call;
    if (SUCCEEDED(services->ExecMethod(path.bstrVal, method,
                                       WBEM_FLAG_RETURN_IMMEDIATELY, nullptr,
                                       given.Get(), nullptr, &call)) &&
        call) {
      LONG status = 0;
      call->GetCallStatus(kWmiWait, &status);
    }
  }
  SysFreeString(kind);
  SysFreeString(method);
  VariantClear(&path);
}

// Other screens, which say their brightness over the cable by DDC/CI
// if they are made to.
std::vector<PHYSICAL_MONITOR> OtherScreens() {
  std::vector<PHYSICAL_MONITOR> screens;
  EnumDisplayMonitors(
      nullptr, nullptr,
      [](HMONITOR monitor, HDC, LPRECT, LPARAM found) -> BOOL {
        auto& screens = *reinterpret_cast<std::vector<PHYSICAL_MONITOR>*>(found);
        DWORD count = 0;
        if (!GetNumberOfPhysicalMonitorsFromHMONITOR(monitor, &count) ||
            count == 0) {
          return TRUE;
        }
        std::vector<PHYSICAL_MONITOR> these(count);
        if (GetPhysicalMonitorsFromHMONITOR(monitor, count, these.data())) {
          screens.insert(screens.end(), these.begin(), these.end());
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&screens));
  return screens;
}

void Forget(std::vector<PHYSICAL_MONITOR>& screens) {
  if (!screens.empty()) {
    DestroyPhysicalMonitors(static_cast<DWORD>(screens.size()),
                            screens.data());
  }
}

// The laptop's own screen if there is one, else the first other screen
// that says.
std::optional<int> GetBrightness() {
  if (std::optional<int> built_in = GetBuiltInBrightness()) return built_in;
  std::vector<PHYSICAL_MONITOR> screens = OtherScreens();
  std::optional<int> percent;
  for (const PHYSICAL_MONITOR& screen : screens) {
    DWORD least = 0, now = 0, most = 0;
    if (GetMonitorBrightness(screen.hPhysicalMonitor, &least, &now, &most) &&
        most > least) {
      percent = static_cast<int>((now - least) * 100 / (most - least));
      break;
    }
  }
  Forget(screens);
  return percent;
}

// Every screen that can be set, so they stay alike.
void SetBrightness(int percent) {
  SetBuiltInBrightness(percent);
  std::vector<PHYSICAL_MONITOR> screens = OtherScreens();
  for (const PHYSICAL_MONITOR& screen : screens) {
    DWORD least = 0, now = 0, most = 0;
    if (GetMonitorBrightness(screen.hPhysicalMonitor, &least, &now, &most) &&
        most > least) {
      SetMonitorBrightness(screen.hPhysicalMonitor,
                           least + (most - least) * percent / 100);
    }
  }
  Forget(screens);
}

// As the Colours page of Settings does: apps and Windows itself, then
// told to every open window so they redraw.
void SetDark(bool dark) {
  const DWORD light = dark ? 0 : 1;
  const wchar_t* key =
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
  for (const wchar_t* name : {L"AppsUseLightTheme", L"SystemUsesLightTheme"}) {
    RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_DWORD, &light,
                    sizeof(light));
  }
  SendMessageTimeoutW(HWND_BROADCAST, WM_SETTINGCHANGE, 0,
                      reinterpret_cast<LPARAM>(L"ImmersiveColorSet"),
                      SMTO_ABORTIFHUNG, 200, nullptr);
}

int Percent(const EncodableValue* value) {
  const int* number = value ? std::get_if<int>(value) : nullptr;
  return number ? std::clamp(*number, 0, 100) : 0;
}

EncodableValue OrNull(std::optional<int> percent) {
  return percent ? EncodableValue(*percent) : EncodableValue();
}

}  // namespace

bool HandleSystemSetting(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>>& result,
    const OffThread& off_thread) {
  const std::string& name = call.method_name();
  const EncodableValue* argument = call.arguments();
  if (name == "getVolume") {
    result->Success(OrNull(GetVolume()));
  } else if (name == "setVolume") {
    SetVolume(Percent(argument));
    result->Success();
  } else if (name == "setMuted") {
    const bool* muted = argument ? std::get_if<bool>(argument) : nullptr;
    SetMuted(muted && *muted);
    result->Success();
  } else if (name == "getBrightness") {
    // WMI and each screen's cable take a while.
    off_thread([] { return OrNull(GetBrightness()); });
  } else if (name == "setBrightness") {
    const int percent = Percent(argument);
    off_thread([percent] {
      SetBrightness(percent);
      return EncodableValue();
    });
  } else if (name == "listOutputs") {
    result->Success(EncodableValue(Outputs()));
  } else if (name == "useOutput") {
    const std::string* id =
        argument ? std::get_if<std::string>(argument) : nullptr;
    if (id) UseOutput(*id);
    result->Success();
  } else if (name == "setDark") {
    // Every open window is told, and slow ones add up.
    const bool* dark = argument ? std::get_if<bool>(argument) : nullptr;
    const bool on = dark && *dark;
    off_thread([on] {
      SetDark(on);
      return EncodableValue();
    });
  } else {
    return false;
  }
  return true;
}
