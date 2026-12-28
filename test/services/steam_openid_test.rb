require "test_helper"

class SteamOpenidTest < ActiveSupport::TestCase
  STEAM_ID = "76561199079570785"
  PARAMS = {
    "openid.ns" => "http://specs.openid.net/auth/2.0",
    "openid.mode" => "id_res",
    "openid.claimed_id" => "https://steamcommunity.com/openid/id/#{STEAM_ID}",
    "openid.signed" => "signed,op_endpoint,claimed_id,identity,return_to,response_nonce,assoc_handle",
    "openid.sig" => "abc"
  }.freeze

  def steam_answer(body, ok: true)
    response = (ok ? Net::HTTPOK : Net::HTTPBadGateway).new("1.1", ok ? "200" : "502", "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, body)
    response
  end

  def verify(params = PARAMS, answer: "ns:http://specs.openid.net/auth/2.0\nis_valid:true\n", ok: true)
    response = steam_answer(answer, ok: ok)
    @sent = nil
    stub_module_method(Net::HTTP, :post_form, ->(_uri, sent) { @sent = sent; response }) do
      SteamOpenid.verify_steam_id(params)
    end
  end

  test "the steam id, once Steam confirms its own signature" do
    assert_equal STEAM_ID, verify
    assert_equal "check_authentication", @sent["openid.mode"]
    assert_equal "abc", @sent["openid.sig"]
  end

  test "nobody, when Steam says no, fails, or only seems to say yes" do
    assert_nil verify(answer: "ns:http://specs.openid.net/auth/2.0\nis_valid:false\n")
    assert_nil verify(answer: "ns:is_valid:true\nis_valid:false\n")
    assert_nil verify(ok: false)
  end

  test "nobody, when the signature doesn't cover the steam id" do
    assert_nil verify(PARAMS.merge("openid.signed" => "signed,identity,return_to,response_nonce"))
    assert_nil verify(PARAMS.except("openid.signed"))
    assert_nil @sent
  end

  test "nobody, for an id that isn't Steam's" do
    assert_nil verify(PARAMS.merge("openid.claimed_id" => "https://evil.example/openid/id/#{STEAM_ID}"))
  end

  test "Steam gets the real namespace, whatever the callback said" do
    verify(PARAMS.merge("openid.ns" => "x\nis_valid:true"))

    assert_equal "http://specs.openid.net/auth/2.0", @sent["openid.ns"]
  end

  # In production the question goes through the steam-openid-check Lambda instead (Steam blocked the server).
  def verify_through_lambda(params = PARAMS, answer: '{"valid": true, "status": 200}', error: nil)
    client = Aws::Lambda::Client.new(stub_responses: true, region: "eu-central-1")
    client.stub_responses(:invoke, error || ->(context) { @invoked = context.params; { status_code: 200, payload: StringIO.new(answer) } })
    @invoked = nil
    stub_module_method(SteamOpenid, :through_lambda?, true) do
      stub_module_method(SteamOpenid, :lambda_client, client) do
        stub_module_method(Net::HTTP, :post_form, ->(*) { flunk "asked Steam directly" }) do
          SteamOpenid.verify_steam_id(params)
        end
      end
    end
  end

  test "through the Lambda: the steam id, once Steam said yes there" do
    assert_equal STEAM_ID, verify_through_lambda

    assert_equal "steam-openid-check", @invoked[:function_name]
    sent = JSON.parse(@invoked[:payload])["params"]
    assert_equal "check_authentication", sent["openid.mode"]
    assert_equal "abc", sent["openid.sig"]
  end

  test "through the Lambda: nobody, when Steam says no there, or the Lambda fails" do
    assert_nil verify_through_lambda(answer: '{"valid": false, "status": 200}')
    assert_nil verify_through_lambda(answer: '{"valid": "true"}')
    assert_nil verify_through_lambda(answer: "not json")
    assert_nil verify_through_lambda(error: "ServiceException")
  end

  test "through the Lambda: the checks before asking still apply" do
    assert_nil verify_through_lambda(PARAMS.merge("openid.claimed_id" => "https://evil.example/openid/id/#{STEAM_ID}"))
    assert_nil verify_through_lambda(PARAMS.except("openid.signed"))
    assert_nil @invoked
  end

  test "only production goes through the Lambda" do
    assert_not SteamOpenid.through_lambda?
  end
end
