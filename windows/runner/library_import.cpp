#include "library_import.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <memory>
#include <string>
#include <utility>

#include "utils.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

struct Request {
  std::wstring title;
  std::wstring pattern;
  bool multiple = false;
  bool folder = false;
};

// Titles and extension patterns are the app's own ASCII text.
std::wstring TextArgument(const EncodableMap& arguments, const char* key) {
  const auto it = arguments.find(EncodableValue(key));
  if (it == arguments.end()) return {};
  const auto* text = std::get_if<std::string>(&it->second);
  return text ? std::wstring(text->begin(), text->end()) : std::wstring();
}

bool FlagArgument(const EncodableMap& arguments, const char* key) {
  const auto it = arguments.find(EncodableValue(key));
  if (it == arguments.end()) return false;
  const auto* flag = std::get_if<bool>(&it->second);
  return flag && *flag;
}

// Run on the window's own STA (initialized by wWinMain). The shell pumps that
// thread's messages while the dialog is modal, including focus changes.
HRESULT Pick(HWND owner, const Request& request, EncodableList& paths) {
  ComPtr<IFileOpenDialog> dialog;
  HRESULT hr = CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog));
  if (FAILED(hr)) return hr;

  FILEOPENDIALOGOPTIONS options;
  hr = dialog->GetOptions(&options);
  if (FAILED(hr)) return hr;
  options = options | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR |
            FOS_DONTADDTORECENT;
  if (request.folder) {
    options = options | FOS_PICKFOLDERS;
  } else {
    options = options | FOS_FILEMUSTEXIST;
  }
  if (request.multiple) options = options | FOS_ALLOWMULTISELECT;
  hr = dialog->SetOptions(options);
  if (FAILED(hr)) return hr;
  if (!request.folder) {
    const COMDLG_FILTERSPEC filter{L"Files", request.pattern.c_str()};
    hr = dialog->SetFileTypes(1, &filter);
    if (FAILED(hr)) return hr;
  }
  hr = dialog->SetTitle(request.title.c_str());
  if (FAILED(hr)) return hr;
  hr = dialog->Show(owner);
  if (FAILED(hr)) return hr;

  ComPtr<IShellItemArray> items;
  hr = dialog->GetResults(&items);
  if (FAILED(hr)) return hr;
  DWORD count = 0;
  hr = items->GetCount(&count);
  if (FAILED(hr)) return hr;
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    hr = items->GetItemAt(i, &item);
    if (FAILED(hr)) return hr;
    PWSTR path = nullptr;
    hr = item->GetDisplayName(SIGDN_FILESYSPATH, &path);
    if (FAILED(hr)) return hr;
    auto utf8 = Utf8FromUtf16(path);
    CoTaskMemFree(path);
    if (utf8.empty()) return E_INVALIDARG;
    paths.emplace_back(std::move(utf8));
  }
  return S_OK;
}

}  // namespace

void RegisterLibraryImport(flutter::FlutterViewController* controller) {
  flutter::MethodChannel<EncodableValue> channel(
      controller->engine()->messenger(), "chessever.desktop/library_import",
      &flutter::StandardMethodCodec::GetInstance());
  const HWND view = controller->view()->GetNativeWindow();
  channel.SetMethodCallHandler(
      [view](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        const auto* arguments = std::get_if<EncodableMap>(call.arguments());
        if (call.method_name() != "open" || !arguments) {
          result->NotImplemented();
          return;
        }
        Request request;
        request.title = TextArgument(*arguments, "title");
        request.pattern = TextArgument(*arguments, "pattern");
        request.multiple = FlagArgument(*arguments, "multiple");
        request.folder = FlagArgument(*arguments, "folder");
        if (!request.folder && request.pattern.empty()) {
          result->Error("invalid_filter", "Missing chess file filter.");
          return;
        }
        const HWND owner = GetAncestor(view, GA_ROOT);
        if (!owner || GetWindowThreadProcessId(owner, nullptr) !=
                          GetCurrentThreadId()) {
          result->NotImplemented();
          return;
        }
        EncodableList paths;
        const HRESULT hr = Pick(owner, request, paths);
        if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
          result->Success();
        } else if (FAILED(hr)) {
          result->Error("file_dialog", "Could not open the selected files.",
                        EncodableValue(static_cast<int32_t>(hr)));
        } else {
          result->Success(EncodableValue(std::move(paths)));
        }
      });
}
