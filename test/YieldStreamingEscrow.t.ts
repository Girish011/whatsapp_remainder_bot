import { expect } from "chai";
import { ethers } from "hardhat";

async function setTime(ts: number) {
  await ethers.provider.send("evm_setNextBlockTimestamp", [ts]);
  await ethers.provider.send("evm_mine", []);
}

describe("YieldStreamingEscrow", () => {
  it("streams vested shares and yield boosts later claims", async () => {
    const [sender, recipient] = await ethers.getSigners();

    const MockERC20 = await ethers.getContractFactory("MockERC20");
    const usdc = await MockERC20.deploy("Mock USDC", "mUSDC", 18);

    const MockYieldVault = await ethers.getContractFactory("MockYieldVault");
    const vault = await MockYieldVault.deploy(await usdc.getAddress());

    const Escrow = await ethers.getContractFactory("YieldStreamingEscrow");
    const escrow = await Escrow.deploy();

    const deposit = ethers.parseUnits("1000", 18);
    await usdc.mint(sender.address, deposit);
    await usdc.connect(sender).approve(await escrow.getAddress(), deposit);

    const now = (await ethers.provider.getBlock("latest"))!.timestamp;
    const start = now + 10;
    const end = start + 100;

    const tx = await escrow
      .connect(sender)
      .createStream(await vault.getAddress(), recipient.address, deposit, start, end, true);
    const receipt = await tx.wait();
    const created = receipt!.logs
      .map((l) => {
        try {
          return escrow.interface.parseLog(l as any);
        } catch {
          return null;
        }
      })
      .find((p) => p?.name === "StreamCreated");

    const streamId = created!.args.streamId as bigint;

    // Halfway through: claim ~50% shares.
    await setTime(start + 50);
    const preBal1 = await usdc.balanceOf(recipient.address);
    const claim1 = await escrow.connect(recipient).claim(streamId);
    await claim1.wait();
    const postBal1 = await usdc.balanceOf(recipient.address);
    const received1 = postBal1 - preBal1;

    expect(received1).to.be.greaterThan(0n);

    // Inject yield into the vault; remaining shares are now worth more.
    await usdc.mint(sender.address, ethers.parseUnits("500", 18));
    await usdc.connect(sender).approve(await vault.getAddress(), ethers.parseUnits("500", 18));
    // We mint yield directly via the vault helper.
    await vault.simulateYield(ethers.parseUnits("500", 18));

    // Near the end: claim remaining vested shares. Should be > remaining principal due to yield.
    await setTime(end + 1);
    const preBal2 = await usdc.balanceOf(recipient.address);
    await (await escrow.connect(recipient).claim(streamId)).wait();
    const postBal2 = await usdc.balanceOf(recipient.address);
    const received2 = postBal2 - preBal2;

    // Remaining principal would be ~500, but with yield it should be bigger.
    expect(received2).to.be.greaterThan(ethers.parseUnits("500", 18));
  });

  it("cancel returns unvested value to sender and preserves vested claims", async () => {
    const [sender, recipient] = await ethers.getSigners();

    const MockERC20 = await ethers.getContractFactory("MockERC20");
    const token = await MockERC20.deploy("Mock Token", "MTK", 18);

    const MockYieldVault = await ethers.getContractFactory("MockYieldVault");
    const vault = await MockYieldVault.deploy(await token.getAddress());

    const Escrow = await ethers.getContractFactory("YieldStreamingEscrow");
    const escrow = await Escrow.deploy();

    const deposit = ethers.parseUnits("100", 18);
    await token.mint(sender.address, deposit);
    await token.connect(sender).approve(await escrow.getAddress(), deposit);

    const now = (await ethers.provider.getBlock("latest"))!.timestamp;
    const start = now + 10;
    const end = start + 100;

    const tx = await escrow
      .connect(sender)
      .createStream(await vault.getAddress(), recipient.address, deposit, start, end, true);
    const receipt = await tx.wait();
    const created = receipt!.logs
      .map((l) => {
        try {
          return escrow.interface.parseLog(l as any);
        } catch {
          return null;
        }
      })
      .find((p) => p?.name === "StreamCreated");
    const streamId = created!.args.streamId as bigint;

    await setTime(start + 25); // 25% vested

    const senderPre = await token.balanceOf(sender.address);
    await (await escrow.connect(sender).cancel(streamId)).wait();
    const senderPost = await token.balanceOf(sender.address);

    expect(senderPost).to.be.greaterThan(senderPre); // got unvested back

    // Recipient can still claim vested portion.
    const recPre = await token.balanceOf(recipient.address);
    await (await escrow.connect(recipient).claim(streamId)).wait();
    const recPost = await token.balanceOf(recipient.address);
    expect(recPost).to.be.greaterThan(recPre);
  });
});
