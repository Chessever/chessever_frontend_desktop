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
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

// Run on the window's own STA (initialized by wWinMain). The shell pumps that
// thread's messages while the dialog is modal, including focus changes.
HRESULT PickFiles(HWND owner, const std::wstring& pattern, EncodableList& paths) {
  ComPtr<IFileOpenDialog> dialog;
  HRESULT hr = CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog));
  if (FAILED(hr)) return hr;

  FILEOPENDIALOGOPTIONS options;
  hr = dialog->GetOptions(&options);
  if (FAILED(hr)) return hr;
  hr = dialog->SetOptions(options | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR |
                          FOS_FILEMUSTEXIST | FOS_ALLOWMULTISELECT |
                          FOS_DONTADDTORECENT);
  if (FAILED(hr)) return hr;
  const COMDLG_FILTERSPEC filter{L"Files", pattern.c_str()};
  hr = dialog->SetFileTypes(1, &filter);
  if (FAILED(hr)) return hr;
  hr = dialog->SetTitle(L"Import chess files");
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
        if (call.method_name() != "pickFiles") {
          result->NotImplemented();
          return;
        }
        const auto* pattern = std::get_if<std::string>(call.arguments());
        if (!pattern || pattern->empty()) {
          result->Error("invalid_filter", "Missing chess file filter.");
          return;
        }
        const HWND owner = GetAncestor(view, GA_ROOT);
        if (!owner || GetWindowThreadProcessId(owner, nullptr) !=
                          GetCurrentThreadId()) {
          result->NotImplemented();
          return;
        }
        // The filter consists only of the app's ASCII extension patterns.
        EncodableList paths;
        const HRESULT hr = PickFiles(
            owner, std::wstring(pattern->begin(), pattern->end()), paths);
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
