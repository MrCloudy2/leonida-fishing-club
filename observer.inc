Slot* slotOf(uint64_t id);
#include "prompt.inc"
// Included within ViceHook trace.cpp. Reuse its native binding, without enabling console tracing.
club::Tracker fish;
std::mutex fishLock;
std::atomic<bool> clubActive{false};
bool clubId(uint64_t id) {
    return (prompt::enabled && prompt::find(id)) || id==club::modelId || id==club::boneId || id==club::weightId;
}
void observeClub(NativeContext* ctx, Slot* s) {
    if(prompt::enabled && prompt::find(s->id)) return prompt::observe(ctx,s);
    const int n=ctx->argc;
    uint64_t args[4]{};
    const bool valid=ctx->args && n>=2 && n<=4;
    if(valid) std::memcpy(args,ctx->args,n*sizeof(uint64_t));
    s->orig(ctx);
    if(!valid || !clubActive.load()) return;
    uint64_t result=s->id==club::modelId && ctx->ret && ctx->retc>0 ? ctx->ret[0] : 0;
    std::lock_guard<std::mutex> guard(fishLock);
    fish.observe(s->id,args,n,result,GetTickCount64());
}
