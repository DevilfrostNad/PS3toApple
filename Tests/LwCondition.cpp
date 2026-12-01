#include "ppu_sysprx.cpp"
#include <array>
#include <atomic>
#include <cassert>
#include <thread>

static std::array<std::atomic<uint32_t>, 128> memory;
static constexpr uint32_t condition = 16, mutex_ea = 64;

extern "C" uint32_t vm_read32(uint64_t ea) { return memory.at(ea / 4).load(); }
extern "C" void vm_write32(uint64_t ea, uint32_t value) { memory.at(ea / 4).store(value); }
extern "C" void ppu_thread_note_block(uint64_t) {}

int main()
{
    ppu_context producer = {};
    producer.thread_id = 1;
    producer.gpr[3] = condition;
    producer.gpr[4] = mutex_ea;
    sys_lwcond_create(&producer);
    assert(producer.gpr[3] == 0);

    auto* slot = lwm_slot(mutex_ea);
    assert(slot);
    std::atomic<bool> entered{false}, returned{false};
    std::thread consumer([&] {
        assert(lwm_try(slot));
        vm_write32(mutex_ea + LWM_OWNER, 2);
        vm_write32(mutex_ea + LWM_RECUR, 2);
        ppu_context ctx = {};
        ctx.thread_id = 2;
        ctx.gpr[3] = condition;
        entered = true;
        sys_lwcond_wait(&ctx);
        assert(ctx.gpr[3] == 0);
        assert(vm_read32(mutex_ea + LWM_OWNER) == 2);
        assert(vm_read32(mutex_ea + LWM_RECUR) == 2);
        returned = true;
        vm_write32(mutex_ea + LWM_OWNER, 0);
        lwm_release(slot);
    });

    while (!entered) std::this_thread::yield();
    assert(lwm_acquire(slot, 2000000));
    std::this_thread::sleep_for(std::chrono::milliseconds(15));
    assert(!returned);
    producer.gpr[3] = condition;
    producer.gpr[4] = 99;
    sys_lwcond_signal_to(&producer);
    assert(producer.gpr[3] != 0);

    producer.gpr[3] = condition;
    sys_lwcond_signal(&producer);
    assert(producer.gpr[3] == 0);
    lwm_release(slot);
    consumer.join();
    assert(returned && lwm_try(slot));

    vm_write32(mutex_ea + LWM_OWNER, 1);
    vm_write32(mutex_ea + LWM_RECUR, 1);
    producer.gpr[3] = condition;
    producer.gpr[4] = 1500;
    sys_lwcond_wait(&producer);
    assert(producer.gpr[3] == 0x8001000B);
    assert(vm_read32(mutex_ea + LWM_OWNER) == 1);
    lwm_release(slot);
    producer.gpr[3] = condition;
    sys_lwcond_destroy(&producer);
    assert(producer.gpr[3] == 0);
    puts("lwcond wait/signal/timeout/recursive reacquisition PASS");
}
