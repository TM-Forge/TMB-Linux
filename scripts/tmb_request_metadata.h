#ifndef NET_URL_REQUEST_TMB_REQUEST_METADATA_H_
#define NET_URL_REQUEST_TMB_REQUEST_METADATA_H_
#include <cstdint>
#include "base/supports_user_data.h"
namespace net::tmb {
enum class RequestType : uint8_t {
  kOther, kDocument, kSubdocument, kScript, kImage, kStylesheet,
  kXmlHttpRequest, kObject, kMedia, kFont, kWebSocket, kPing, kPopup,
  kUnknown
};
inline constexpr char kRequestMetadataKey = 0;
struct RequestMetadata final : base::SupportsUserData::Data {
  explicit RequestMetadata(RequestType request_type) : type(request_type) {}
  RequestType type;
};
}  // namespace net::tmb
#endif
