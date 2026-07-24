#!/usr/bin/env sh
# shellcheck disable=SC2034
dns_lemdcv_info='Lemarit DCV (Domain Control Validation) API
Site: lemarit.cloud
Docs: github.com/acmesh-official/acme.sh/wiki/dnsapi#dns_lemdcv
Options:
 LEMCV_API_KEY API key of a client with the "Domain Control Validation (DCV) Client" role
Optional:
 LEMCV_API_URL Override API endpoint (default https://dcv-api.lemarit.cloud)
Issues: github.com/acmesh-official/acme.sh/issues
'

LEMCV_API_URL_DEFAULT="https://dcv-api.lemarit.cloud"

########  Public functions #####################

#Usage: dns_lemdcv_add   _acme-challenge.foobar.example.com   "d41d8cd98f00b204e9800998ecf8427e"
#Set the TXT challenge record via the Lemarit DCV API.
dns_lemdcv_add() {
  fulldomain=$1
  txtvalue=$2
  _info "Using Lemarit DCV API"
  _debug fulldomain "$fulldomain"
  _debug txtvalue "$txtvalue"

  LEMCV_API_KEY="${LEMCV_API_KEY:-$(_readaccountconf_mutable LEMCV_API_KEY)}"
  LEMCV_API_URL="${LEMCV_API_URL:-$(_readaccountconf_mutable LEMCV_API_URL)}"

  if [ -z "$LEMCV_API_KEY" ]; then
    LEMCV_API_KEY=""
    _err "You did not specify LEMCV_API_KEY yet."
    _err "Please create a DCV client and its API key and try again."
    _err "e.g."
    _err "export LEMCV_API_KEY=xxxxxxxxxxxxxxxx"
    return 1
  fi
  #save the api key to the account conf file.
  _saveaccountconf_mutable LEMCV_API_KEY "$LEMCV_API_KEY"
  if [ -n "$LEMCV_API_URL" ]; then
    _saveaccountconf_mutable LEMCV_API_URL "$LEMCV_API_URL"
  fi

  _debug "Setting TXT challenge record"
  if ! _lemdcv_rest POST "/v1/dns-01/challenge/$fulldomain" "$txtvalue" "text/plain"; then
    _err "Add txt record error."
    return 1
  fi

  #accept any 2xx (API answers 200 on set, but be tolerant of 201/204)
  case "$_code" in
    2*)
      _info "Added, OK"
      return 0
      ;;
  esac

  _err "Add txt record error. HTTP status: $_code"
  _lemdcv_print_error
  return 1
}

#Usage: fulldomain txtvalue
#Remove the txt record after validation.
dns_lemdcv_rm() {
  fulldomain=$1
  txtvalue=$2
  _info "Using Lemarit DCV API"
  _debug fulldomain "$fulldomain"
  _debug txtvalue "$txtvalue"

  LEMCV_API_KEY="${LEMCV_API_KEY:-$(_readaccountconf_mutable LEMCV_API_KEY)}"
  LEMCV_API_URL="${LEMCV_API_URL:-$(_readaccountconf_mutable LEMCV_API_URL)}"

  if [ -z "$LEMCV_API_KEY" ]; then
    LEMCV_API_KEY=""
    _err "You did not specify LEMCV_API_KEY yet."
    return 1
  fi

  _debug "Removing TXT challenge record"
  if ! _lemdcv_rest DELETE "/v1/dns-01/challenge/$fulldomain/$txtvalue"; then
    _err "Delete txt record error."
    return 1
  fi

  #accept any 2xx (live API answers 204 No Content on successful delete; spec says 200)
  case "$_code" in
    2*)
      _info "Deleted, OK"
      return 0
      ;;
  esac

  _err "Delete txt record error. HTTP status: $_code"
  _lemdcv_print_error
  return 1
}

####################  Private functions below ##################################

#Make a Lemarit DCV API request.
#Usage: _lemdcv_rest  <method>  <endpoint>  [data]  [content-type]
_lemdcv_rest() {
  m="$1"
  ep="$2"
  data="$3"
  ct="$4"

  LEMCV_API_URL="${LEMCV_API_URL:-$LEMCV_API_URL_DEFAULT}"
  #strip a trailing slash to avoid double slashes
  LEMCV_API_URL="$(printf "%s" "$LEMCV_API_URL" | sed 's#/$##')"
  url="$LEMCV_API_URL$ep"
  _debug "http method" "$m"
  _debug "_lemdcv_rest url" "$url"

  #Content-Type is passed to _post as its 5th argument only. Setting it again
  #via _H3 would make acme.sh send two Content-Type headers, which the
  #Spring/Tomcat backend rejects with HTTP 400 before the controller runs.
  export _H1="apiKey: $LEMCV_API_KEY"
  export _H2="Accept: application/json"
  export _H3=""

  if [ "$m" = "GET" ]; then
    response="$(_get "$url")"
  else
    _secure_debug2 data "$data"
    response="$(_post "$data" "$url" "" "$m" "$ct")"
  fi
  _ret="$?"
  _code="$(grep "^HTTP" "$HTTP_HEADER" | _tail_n 1 | cut -d " " -f 2 | tr -d "\\r\\n")"
  _debug "http response code" "$_code"
  #the API response is not a secret; show it in debug so error causes are visible
  _debug2 response "$response"
  if [ "$_ret" != "0" ]; then
    _err "error $url"
    return 1
  fi

  response="$(printf "%s" "$response" | _normalizeJson)"
  return 0
}

#Print a human-readable error message from the API ErrorResponseSchema if present.
#Falls back to a hint when the response is not the JSON ErrorResponseSchema
#(e.g. a framework/gateway rejection such as a raw Tomcat "HTTP 400" HTML page).
_lemdcv_print_error() {
  if [ -z "$response" ]; then
    return 0
  fi
  _msg="$(printf "%s" "$response" | _egrep_o '"localizedMessage"[ ]*:[ ]*"[^"]*"' | sed 's/.*:[ ]*"//;s/"$//')"
  if [ -n "$_msg" ]; then
    _err "API message: $_msg"
    _msg="$(printf "%s" "$response" | _egrep_o '"message"[ ]*:[ ]*"[^"]*"' | sed 's/.*:[ ]*"//;s/"$//')"
    if [ -n "$_msg" ]; then
      _debug "API error message" "$_msg"
    fi
    return 0
  fi
  _err "API returned a non-JSON error (HTTP $_code); run with --debug 2 to see the raw response body."
}